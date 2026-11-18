#include "windows_shell.h"

#include <dwmapi.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_sink.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_call.h>
#include <flutter/method_channel.h>
#include <flutter/method_result.h>
#include <flutter/standard_method_codec.h>
#include <propkey.h>
#include <propvarutil.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <taskschd.h>
#include <wlanapi.h>

#include <sddl.h>

#include <algorithm>
#include <cstring>
#include <thread>
#include <vector>

#include "resource.h"
#include "utils.h"
#include "win32_window.h"

namespace {

#ifndef MOD_NOREPEAT
#define MOD_NOREPEAT 0x4000
#endif

// Per logon session. The object itself is restricted to this user (see
// UserOnlySecurity), so other users and sandboxed processes cannot squat it.
constexpr wchar_t kMutexName[] = L"Local\\ThujiaSingleInstance";
constexpr DWORD kMaxForwardBytes = 64 * 1024;
constexpr wchar_t kAppUserModelId[] = L"com.vpnmastery.thujia";
constexpr wchar_t kTaskName[] = L"Thujia";
// Stable identity so NIM_ADD after hide/show or explorer restart replaces
// the existing tray slot instead of creating a second icon.
static const GUID kTrayIconGuid = {
    0xb8e4c2a1,
    0x7d3f,
    0x4a91,
    {0x9e, 0x12, 0x54, 0x68, 0x75, 0x6a, 0x69, 0x61}};

#ifndef NIF_SHOWTIP
#define NIF_SHOWTIP 0x00000080
#endif
constexpr int kHotkeyId = 1;
constexpr UINT kIdShow = 40001;
constexpr UINT kIdConnect = 40002;
constexpr UINT kIdDisconnect = 40003;
constexpr UINT kIdExit = 40004;

constexpr const wchar_t* kProtocolSchemes[] = {
    L"vless",       L"vmess",    L"trojan",    L"ss",        L"ssr",
    L"hysteria2",   L"hy2",      L"wireguard", L"wg",        L"naive",
    L"mieru",       L"mierus",   L"tt",        L"olcrtc",    L"qwdtt",
    L"wdtt",        L"csqtt",    L"awg",       L"amneziawg", L"anytls",
    L"tuic",        L"socks",    L"socks5",    L"socks5h",
};

// Registered by older builds; removed again if they still point at us.
constexpr const wchar_t* kLegacySchemes[] = {L"tg"};

bool IsProtocolScheme(const std::string& scheme) {
  const std::wstring wide = Utf16FromUtf8(scheme);
  for (const wchar_t* known : kProtocolSchemes) {
    if (_wcsicmp(wide.c_str(), known) == 0) {
      return true;
    }
  }
  return false;
}

std::wstring ExePath() {
  wchar_t buf[MAX_PATH];
  const DWORD n = GetModuleFileNameW(nullptr, buf, MAX_PATH);
  if (n == 0 || n >= MAX_PATH) {
    return {};
  }
  return std::wstring(buf, n);
}

std::wstring ExeDir() {
  std::wstring path = ExePath();
  const size_t slash = path.find_last_of(L"\\/");
  if (slash == std::wstring::npos) {
    return path;
  }
  return path.substr(0, slash);
}

bool CommandLineHasFlag(const wchar_t* flag) {
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return false;
  }
  bool found = false;
  for (int i = 1; i < argc; ++i) {
    if (_wcsicmp(argv[i], flag) == 0) {
      found = true;
      break;
    }
  }
  LocalFree(argv);
  return found;
}

std::string CurrentWifiSsid() {
  HANDLE client = nullptr;
  DWORD negotiated = 0;
  if (WlanOpenHandle(2, nullptr, &negotiated, &client) != ERROR_SUCCESS) {
    return {};
  }
  PWLAN_INTERFACE_INFO_LIST ifaces = nullptr;
  std::string ssid;
  if (WlanEnumInterfaces(client, nullptr, &ifaces) == ERROR_SUCCESS &&
      ifaces != nullptr) {
    for (DWORD i = 0; i < ifaces->dwNumberOfItems; ++i) {
      DWORD data_size = 0;
      WLAN_OPCODE_VALUE_TYPE opcode_type{};
      PWLAN_CONNECTION_ATTRIBUTES attrs = nullptr;
      const DWORD q = WlanQueryInterface(
          client, &ifaces->InterfaceInfo[i].InterfaceGuid,
          wlan_intf_opcode_current_connection, nullptr, &data_size,
          reinterpret_cast<PVOID*>(&attrs), &opcode_type);
      if (q == ERROR_SUCCESS && attrs != nullptr) {
        if (attrs->isState == wlan_interface_state_connected) {
          const DOT11_SSID& d = attrs->wlanAssociationAttributes.dot11Ssid;
          if (d.uSSIDLength > 0 && d.uSSIDLength <= DOT11_SSID_MAX_LENGTH) {
            ssid.assign(reinterpret_cast<const char*>(d.ucSSID),
                        d.uSSIDLength);
          }
        }
        WlanFreeMemory(attrs);
        if (!ssid.empty()) {
          break;
        }
      }
    }
    WlanFreeMemory(ifaces);
  }
  WlanCloseHandle(client, nullptr);
  return ssid;
}

bool IsProcessElevated() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return false;
  }
  TOKEN_ELEVATION elevation{};
  DWORD size = 0;
  const BOOL ok = GetTokenInformation(token, TokenElevation, &elevation,
                                      sizeof(elevation), &size);
  CloseHandle(token);
  return ok == TRUE && elevation.TokenIsElevated != 0;
}

// String SID of this process's user. The elevated and the filtered token
// of one logon share it.
std::wstring CurrentUserSid() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return {};
  }
  std::wstring out;
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  if (size > 0) {
    std::vector<BYTE> buf(size);
    if (GetTokenInformation(token, TokenUser, buf.data(), size, &size)) {
      LPWSTR str = nullptr;
      if (ConvertSidToStringSidW(
              reinterpret_cast<TOKEN_USER*>(buf.data())->User.Sid, &str)) {
        out = str;
        LocalFree(str);
      }
    }
  }
  CloseHandle(token);
  return out;
}

// This user and SYSTEM only, medium integrity label: an elevated instance
// stays reachable from the normal shell, while low-integrity (sandboxed)
// processes and other users are refused by the kernel.
class UserOnlySecurity {
 public:
  UserOnlySecurity() {
    const std::wstring sid = CurrentUserSid();
    if (sid.empty()) {
      return;
    }
    const std::wstring sddl =
        L"D:P(A;;GA;;;" + sid + L")(A;;GA;;;SY)S:(ML;;NW;;;ME)";
    if (ConvertStringSecurityDescriptorToSecurityDescriptorW(
            sddl.c_str(), SDDL_REVISION_1, &sd_, nullptr)) {
      sa_.nLength = sizeof(sa_);
      sa_.lpSecurityDescriptor = sd_;
      sa_.bInheritHandle = FALSE;
    }
  }
  ~UserOnlySecurity() {
    if (sd_ != nullptr) {
      LocalFree(sd_);
    }
  }
  UserOnlySecurity(const UserOnlySecurity&) = delete;
  UserOnlySecurity& operator=(const UserOnlySecurity&) = delete;
  SECURITY_ATTRIBUTES* get() { return sd_ != nullptr ? &sa_ : nullptr; }

 private:
  PSECURITY_DESCRIPTOR sd_ = nullptr;
  SECURITY_ATTRIBUTES sa_{};
};

std::wstring InstancePipeName() {
  DWORD session = 0;
  ProcessIdToSessionId(GetCurrentProcessId(), &session);
  return L"\\\\.\\pipe\\Thujia-" + CurrentUserSid() + L"-" +
         std::to_wstring(session);
}

std::wstring ReadForwardedCommand(HANDLE pipe) {
  std::vector<char> data;
  char buf[4096];
  for (;;) {
    DWORD got = 0;
    const BOOL ok = ReadFile(pipe, buf, sizeof(buf), &got, nullptr);
    data.insert(data.end(), buf, buf + got);
    if (data.size() > kMaxForwardBytes) {
      return {};
    }
    if (ok) {
      break;
    }
    if (GetLastError() != ERROR_MORE_DATA) {
      return {};
    }
  }
  std::wstring cmd(reinterpret_cast<const wchar_t*>(data.data()),
                   data.size() / sizeof(wchar_t));
  while (!cmd.empty() && cmd.back() == L'\0') {
    cmd.pop_back();
  }
  return cmd;
}

// Hands this process's command line to the running instance. The pipe is
// only accepted when it belongs to the process that owns the main window.
bool ForwardCommandLine(DWORD server_pid) {
  const std::wstring name = InstancePipeName();
  const std::wstring cmd = GetCommandLineW();
  for (int i = 0; i < 50; ++i) {
    HANDLE pipe = CreateFileW(name.c_str(), GENERIC_WRITE, 0, nullptr,
                              OPEN_EXISTING,
                              SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION,
                              nullptr);
    if (pipe == INVALID_HANDLE_VALUE) {
      if (GetLastError() == ERROR_PIPE_BUSY) {
        WaitNamedPipeW(name.c_str(), 100);
      } else {
        Sleep(100);  // The instance has not opened the pipe yet.
      }
      continue;
    }
    ULONG pid = 0;
    bool ok = GetNamedPipeServerProcessId(pipe, &pid) && pid == server_pid;
    if (ok) {
      DWORD written = 0;
      const DWORD bytes = static_cast<DWORD>(
          std::min<size_t>(cmd.size() * sizeof(wchar_t), kMaxForwardBytes));
      ok = WriteFile(pipe, cmd.data(), bytes, &written, nullptr) &&
           written == bytes;
    }
    CloseHandle(pipe);
    return ok;
  }
  return false;
}

bool AcquireInstanceMutex(HANDLE* out, SECURITY_ATTRIBUTES* sa) {
  *out = CreateMutexW(sa, TRUE, kMutexName);
  if (*out == nullptr) {
    // Held by an instance whose object we may not open: it is running.
    return GetLastError() != ERROR_ACCESS_DENIED;
  }
  if (GetLastError() != ERROR_ALREADY_EXISTS) {
    return true;
  }
  CloseHandle(*out);
  *out = nullptr;
  return false;
}

bool AsBool(const flutter::EncodableValue* value, bool fallback) {
  if (value == nullptr) {
    return fallback;
  }
  if (const auto* b = std::get_if<bool>(value)) {
    return *b;
  }
  return fallback;
}

std::string AsString(const flutter::EncodableValue* value) {
  if (value == nullptr) {
    return {};
  }
  if (const auto* s = std::get_if<std::string>(value)) {
    return *s;
  }
  return {};
}

std::string MapString(const flutter::EncodableMap& map, const char* key) {
  const auto it = map.find(flutter::EncodableValue(std::string(key)));
  if (it == map.end()) {
    return {};
  }
  return AsString(&it->second);
}

IShellLinkW* MakeJumpLink(const wchar_t* exe,
                          const wchar_t* args,
                          const wchar_t* title) {
  IShellLinkW* link = nullptr;
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&link))) ||
      link == nullptr) {
    return nullptr;
  }
  link->SetPath(exe);
  link->SetArguments(args);
  const std::wstring dir = ExeDir();
  link->SetWorkingDirectory(dir.c_str());
  link->SetIconLocation(exe, 0);

  IPropertyStore* store = nullptr;
  if (SUCCEEDED(link->QueryInterface(IID_PPV_ARGS(&store))) && store) {
    PROPVARIANT pv;
    PropVariantInit(&pv);
    if (SUCCEEDED(InitPropVariantFromString(title, &pv))) {
      store->SetValue(PKEY_Title, pv);
      store->Commit();
      PropVariantClear(&pv);
    }
    store->Release();
  }
  return link;
}

BSTR MakeBstr(const wchar_t* value) { return SysAllocString(value); }

}  // namespace

WindowsShell& WindowsShell::Instance() {
  static WindowsShell instance;
  return instance;
}

WindowsShell::WindowsShell() = default;

WindowsShell::~WindowsShell() { Shutdown(); }

void WindowsShell::SetAppUserModelId() {
  SetCurrentProcessExplicitAppUserModelID(kAppUserModelId);
}

bool WindowsShell::TryBecomeSingleton() {
  UserOnlySecurity security;
  SECURITY_ATTRIBUTES* sa = security.get();

  const bool elevated_restart = CommandLineHasFlag(L"--elevated-restart");
  if (AcquireInstanceMutex(&mutex_, sa)) {
    return true;
  }

  // The unelevated process is quitting after UAC. Wait for its mutex
  // instead of forwarding --connect back to it.
  if (elevated_restart) {
    for (int i = 0; i < 80; ++i) {
      Sleep(100);
      if (AcquireInstanceMutex(&mutex_, sa)) {
        return true;
      }
    }
    return false;
  }

  HWND hwnd = nullptr;
  for (int i = 0; i < 50 && hwnd == nullptr; ++i) {
    hwnd = FindWindowW(kThujiaWindowClass, nullptr);
    if (hwnd == nullptr) {
      Sleep(100);
    }
  }
  if (hwnd == nullptr) {
    return false;
  }

  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid != 0) {
    AllowSetForegroundWindow(pid);
  }

  if (pid != 0) {
    ForwardCommandLine(pid);
  }
  return false;
}

// Second instances forward their command line over a named pipe instead of
// WM_COPYDATA: the pipe's ACL and integrity label let the kernel reject
// other users and sandboxed (low-integrity) senders, which a window message
// filter cannot tell apart.
void WindowsShell::StartForwardServer() {
  if (forward_started_ || hwnd_ == nullptr) {
    return;
  }
  forward_started_ = true;
  const std::wstring name = InstancePipeName();
  const HWND target = hwnd_;
  const UINT msg = forward_msg_;
  std::thread([this, name, target, msg]() {
    UserOnlySecurity security;
    // FIRST_PIPE_INSTANCE: fail rather than join a pipe someone else made.
    HANDLE pipe = CreateNamedPipeW(
        name.c_str(), PIPE_ACCESS_INBOUND | FILE_FLAG_FIRST_PIPE_INSTANCE,
        PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_WAIT |
            PIPE_REJECT_REMOTE_CLIENTS,
        1, 0, kMaxForwardBytes, 0, security.get());
    if (pipe == INVALID_HANDLE_VALUE) {
      return;
    }
    for (;;) {
      const bool connected = ConnectNamedPipe(pipe, nullptr) ||
                             GetLastError() == ERROR_PIPE_CONNECTED;
      if (connected) {
        std::wstring cmd = ReadForwardedCommand(pipe);
        if (!cmd.empty()) {
          {
            std::lock_guard<std::mutex> lock(forward_mutex_);
            if (forwarded_.size() < 16) {
              forwarded_.push_back(std::move(cmd));
            }
          }
          PostMessageW(target, msg, 0, 0);
        }
      }
      DisconnectNamedPipe(pipe);
    }
  }).detach();
}

void WindowsShell::DrainForwarded() {
  std::deque<std::wstring> batch;
  {
    std::lock_guard<std::mutex> lock(forward_mutex_);
    batch.swap(forwarded_);
  }
  for (const auto& cmd : batch) {
    ParseCommandLine(cmd.c_str(), true);
  }
}

bool WindowsShell::AdoptProcess(DWORD pid) {
  if (pid == 0 || pid == GetCurrentProcessId()) {
    return false;
  }
  if (job_ == nullptr) {
    HANDLE job = CreateJobObjectW(nullptr, nullptr);
    if (job == nullptr) {
      return false;
    }
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &info,
                                 sizeof(info))) {
      CloseHandle(job);
      return false;
    }
    job_ = job;
  }
  HANDLE process =
      OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, pid);
  if (process == nullptr) {
    return false;
  }
  const BOOL ok = AssignProcessToJobObject(job_, process);
  CloseHandle(process);
  return ok == TRUE;
}

void WindowsShell::ConsumeCommandLine(const wchar_t* command_line) {
  ParseCommandLine(command_line, false);
}

void WindowsShell::ParseCommandLine(const wchar_t* command_line,
                                    bool from_other_instance) {
  if (command_line == nullptr) {
    return;
  }
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(command_line, &argc);
  if (argv == nullptr) {
    return;
  }

  bool from_startup = false;
  std::string action;
  std::string text;
  for (int i = 1; i < argc; ++i) {
    const std::wstring arg = argv[i];
    if (arg == L"--connect") {
      action = "connect";
    } else if (arg == L"--disconnect") {
      action = "disconnect";
    } else if (arg == L"--from-startup") {
      from_startup = true;
    } else if (!arg.empty() && arg[0] != L'-') {
      const std::string utf8 = Utf8FromUtf16(arg.c_str());
      const auto colon = utf8.find("://");
      if (colon != std::string::npos &&
          IsProtocolScheme(utf8.substr(0, colon))) {
        action = "import";
        text = utf8;
      }
    }
  }
  LocalFree(argv);

  if (from_startup && !from_other_instance) {
    start_hidden_ = true;
  }

  const bool restore = from_other_instance && !from_startup;
  if (restore) {
    RestoreWindow();
  }
  if (!action.empty()) {
    OfferAction(action, text);
  }
}

void WindowsShell::Bind(Win32Window* window,
                        flutter::BinaryMessenger* messenger) {
  window_ = window;
  hwnd_ = window ? window->GetHandle() : nullptr;
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  if (hwnd_ && taskbar_created_) {
    ChangeWindowMessageFilterEx(hwnd_, taskbar_created_, MSGFLT_ALLOW, nullptr);
  }
  StartForwardServer();

  methods_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.vpnmastery.vpn_mastery/windows",
      &flutter::StandardMethodCodec::GetInstance());
  methods_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        OnMethodCall(call.method_name(), call.arguments(), std::move(result));
      });

  events_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, "com.vpnmastery.vpn_mastery/windows_pending",
      &flutter::StandardMethodCodec::GetInstance());
  events_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                     events)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            pending_sink_ = std::move(events);
            FlushPendingToSink();
            return nullptr;
          },
          [this](const flutter::EncodableValue*)
              -> std::unique_ptr<
                  flutter::StreamHandlerError<flutter::EncodableValue>> {
            pending_sink_.reset();
            return nullptr;
          }));

  AddTrayIcon();
  RebuildJumpList();
}

void WindowsShell::Shutdown() {
  if (hwnd_) {
    KillTimer(hwnd_, quit_timer_id_);
  }
  UnregisterHotkey();
  RemoveTrayIcon();
  if (methods_) {
    methods_->SetMethodCallHandler(nullptr);
    methods_.reset();
  }
  if (events_) {
    events_->SetStreamHandler(nullptr);
    events_.reset();
  }
  pending_sink_.reset();
  window_ = nullptr;
  hwnd_ = nullptr;
  if (mutex_) {
    CloseHandle(mutex_);
    mutex_ = nullptr;
  }
}

bool WindowsShell::HandleMessage(HWND hwnd,
                                 UINT message,
                                 WPARAM wparam,
                                 LPARAM lparam,
                                 LRESULT* result) {
  if (result == nullptr) {
    return false;
  }
  *result = 0;

  if (taskbar_created_ != 0 && message == taskbar_created_) {
    AddTrayIcon();
    return true;
  }
  if (message == forward_msg_) {
    DrainForwarded();
    return true;
  }

  switch (message) {
    case WM_SIZE:
      NotifyWindowState();
      return false;

    case WM_CLOSE:
      if (quitting_) {
        return false;
      }
      if (close_to_tray_) {
        HideWindow();
        return true;
      }
      RequestQuit();
      return true;

    case WM_HOTKEY:
      if (static_cast<int>(wparam) == kHotkeyId) {
        OfferAction("toggle", {});
        return true;
      }
      break;

    case WM_TIMER:
      if (wparam == quit_timer_id_) {
        ForceQuit();
        return true;
      }
      break;

    case WM_DESTROY:
      UnregisterHotkey();
      RemoveTrayIcon();
      return false;

    default:
      if (message == tray_callback_) {
        const UINT event = LOWORD(lparam);
        if (event == WM_CONTEXTMENU || event == WM_RBUTTONUP) {
          ShowTrayMenu();
          return true;
        }
        if (event == NIN_SELECT || event == NIN_KEYSELECT ||
            event == WM_LBUTTONUP) {
          RestoreWindow();
          return true;
        }
        return true;
      }
      break;
  }
  return false;
}

void WindowsShell::OfferAction(const std::string& action,
                               const std::string& text) {
  pending_action_ = action;
  pending_text_ = text;
  if (pending_sink_) {
    pending_sink_->Success(PendingMap());
  }
}

flutter::EncodableValue WindowsShell::PendingMap() const {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("action")] =
      flutter::EncodableValue(pending_action_);
  if (pending_text_.empty()) {
    map[flutter::EncodableValue("text")] = flutter::EncodableValue();
  } else {
    map[flutter::EncodableValue("text")] =
        flutter::EncodableValue(pending_text_);
  }
  return flutter::EncodableValue(map);
}

void WindowsShell::FlushPendingToSink() {
  if (!pending_sink_ || pending_action_.empty()) {
    return;
  }
  pending_sink_->Success(PendingMap());
}

void WindowsShell::RestoreWindow() {
  if (window_ == nullptr) {
    return;
  }
  window_->Restore();
}

void WindowsShell::HideWindow() {
  if (window_ == nullptr) {
    return;
  }
  window_->Hide();
}

void WindowsShell::RequestQuit() {
  if (quitting_) {
    return;
  }
  quitting_ = true;
  OfferAction("quit", {});
  if (hwnd_) {
    SetTimer(hwnd_, quit_timer_id_, 8000, nullptr);
  } else {
    ForceQuit();
  }
}

void WindowsShell::ForceQuit() {
  if (hwnd_) {
    KillTimer(hwnd_, quit_timer_id_);
  }
  UnregisterHotkey();
  RemoveTrayIcon();
  if (window_) {
    window_->SetQuitOnClose(true);
  }
  if (hwnd_) {
    DestroyWindow(hwnd_);
  } else {
    PostQuitMessage(0);
  }
}

void WindowsShell::ReleaseInstanceMutex() {
  if (mutex_ == nullptr) {
    return;
  }
  ReleaseMutex(mutex_);
  CloseHandle(mutex_);
  mutex_ = nullptr;
}

bool WindowsShell::RestartAsAdmin(bool connect) {
  if (IsProcessElevated()) {
    return false;
  }
  const std::wstring exe = ExePath();
  if (exe.empty()) {
    return false;
  }
  std::wstring params = L"--elevated-restart";
  if (connect) {
    params += L" --connect";
  }

  SHELLEXECUTEINFOW sei{};
  sei.cbSize = sizeof(sei);
  sei.fMask = SEE_MASK_NOASYNC;
  sei.hwnd = hwnd_;
  sei.lpVerb = L"runas";
  sei.lpFile = exe.c_str();
  sei.lpParameters = params.c_str();
  sei.nShow = SW_SHOWNORMAL;
  if (!ShellExecuteExW(&sei)) {
    return false;
  }

  ReleaseInstanceMutex();
  return true;
}

NOTIFYICONDATAW WindowsShell::TrayIconData(UINT extra_flags) const {
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = 1;
  nid.guidItem = kTrayIconGuid;
  nid.uFlags = NIF_GUID | extra_flags;
  nid.uCallbackMessage = tray_callback_;
  nid.uVersion = NOTIFYICON_VERSION_4;
  return nid;
}

void WindowsShell::PurgeTrayIcon() {
  if (hwnd_ == nullptr) {
    return;
  }
  NOTIFYICONDATAW guid = TrayIconData(0);
  Shell_NotifyIconW(NIM_DELETE, &guid);
  // Pre-GUID builds identified the icon by hwnd + uID only.
  NOTIFYICONDATAW legacy{};
  legacy.cbSize = sizeof(legacy);
  legacy.hWnd = hwnd_;
  legacy.uID = 1;
  Shell_NotifyIconW(NIM_DELETE, &legacy);
}

void WindowsShell::AddTrayIcon() {
  if (hwnd_ == nullptr) {
    return;
  }
  PurgeTrayIcon();

  NOTIFYICONDATAW nid =
      TrayIconData(NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP);
  nid.hIcon = static_cast<HICON>(LoadImageW(
      GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_SHARED));
  if (nid.hIcon == nullptr) {
    nid.hIcon = LoadIconW(GetModuleHandleW(nullptr),
                          MAKEINTRESOURCEW(IDI_APP_ICON));
  }
  wcsncpy_s(nid.szTip, tip_disconnected_.c_str(), _TRUNCATE);
  if (!Shell_NotifyIconW(NIM_ADD, &nid)) {
    nid.uFlags &= ~NIF_GUID;
    nid.guidItem = GUID{};
    if (!Shell_NotifyIconW(NIM_ADD, &nid)) {
      tray_added_ = false;
      return;
    }
  }
  Shell_NotifyIconW(NIM_SETVERSION, &nid);
  tray_added_ = true;
  UpdateTrayTip();
}

void WindowsShell::RemoveTrayIcon() {
  PurgeTrayIcon();
  tray_added_ = false;
}

void WindowsShell::UpdateTrayTip() {
  if (!tray_added_ || hwnd_ == nullptr) {
    return;
  }
  const std::wstring* tip = &tip_disconnected_;
  if (connecting_) {
    tip = &tip_connecting_;
  } else if (connected_) {
    tip = &tip_connected_;
  } else if (error_) {
    tip = &tip_error_;
  }
  NOTIFYICONDATAW nid = TrayIconData(NIF_TIP | NIF_SHOWTIP);
  wcsncpy_s(nid.szTip, tip->c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void WindowsShell::ShowTrayToast(const std::string& title,
                                 const std::string& text) {
  if (!tray_added_ || hwnd_ == nullptr) {
    return;
  }
  NOTIFYICONDATAW nid = TrayIconData(NIF_INFO | NIF_SHOWTIP);
  const std::wstring wide_title = Utf16FromUtf8(title);
  const std::wstring wide_text = Utf16FromUtf8(text);
  wcsncpy_s(nid.szInfoTitle, wide_title.c_str(), _TRUNCATE);
  wcsncpy_s(nid.szInfo, wide_text.c_str(), _TRUNCATE);
  nid.dwInfoFlags = NIIF_WARNING;
  Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void WindowsShell::OpenFolder(const std::string& path) {
  if (path.empty()) {
    return;
  }
  const std::wstring wide = Utf16FromUtf8(path);
  if (wide.empty()) {
    return;
  }
  ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr, nullptr,
                SW_SHOWNORMAL);
}

void WindowsShell::RevealFile(const std::string& path) {
  if (path.empty()) {
    return;
  }
  const std::wstring wide = Utf16FromUtf8(path);
  if (wide.empty()) {
    return;
  }
  PIDLIST_ABSOLUTE pidl = ILCreateFromPathW(wide.c_str());
  if (pidl != nullptr) {
    SHOpenFolderAndSelectItems(pidl, 0, nullptr, 0);
    ILFree(pidl);
    return;
  }
  const size_t slash = wide.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    OpenFolder(Utf8FromUtf16(wide.substr(0, slash).c_str()));
  }
}

void WindowsShell::ShowTrayMenu() {
  if (hwnd_ == nullptr) {
    return;
  }
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kIdShow, label_show_.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING | ((connected_ || connecting_) ? MF_GRAYED : 0),
              kIdConnect, label_connect_.c_str());
  AppendMenuW(menu, MF_STRING | ((!connected_ && !connecting_) ? MF_GRAYED : 0),
              kIdDisconnect, label_disconnect_.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kIdExit, label_exit_.c_str());

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  const UINT cmd = TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN |
                                            TPM_LEFTALIGN | TPM_RETURNCMD,
                                  pt.x, pt.y, 0, hwnd_, nullptr);
  DestroyMenu(menu);
  PostMessageW(hwnd_, WM_NULL, 0, 0);

  switch (cmd) {
    case kIdShow:
      RestoreWindow();
      break;
    case kIdConnect:
      OfferAction("connect", {});
      break;
    case kIdDisconnect:
      OfferAction("disconnect", {});
      break;
    case kIdExit:
      RequestQuit();
      break;
    default:
      break;
  }
}

void WindowsShell::RegisterHotkey() {
  if (hwnd_ == nullptr) {
    hotkeys_enabled_ = false;
    return;
  }
  UnregisterHotkey();
  hotkeys_enabled_ =
      RegisterHotKey(hwnd_, kHotkeyId, MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT,
                     'T') != 0;
}

void WindowsShell::UnregisterHotkey() {
  if (hwnd_ && hotkeys_enabled_) {
    UnregisterHotKey(hwnd_, kHotkeyId);
  }
  hotkeys_enabled_ = false;
}

void WindowsShell::RebuildJumpList() {
  const std::wstring exe = ExePath();
  if (exe.empty()) {
    return;
  }

  ICustomDestinationList* list = nullptr;
  if (FAILED(CoCreateInstance(CLSID_DestinationList, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list))) ||
      list == nullptr) {
    return;
  }
  list->SetAppID(kAppUserModelId);

  UINT min_slots = 0;
  IObjectArray* removed = nullptr;
  if (FAILED(list->BeginList(&min_slots, IID_PPV_ARGS(&removed)))) {
    list->Release();
    return;
  }
  if (removed) {
    removed->Release();
  }

  IObjectCollection* tasks = nullptr;
  if (FAILED(CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&tasks))) ||
      tasks == nullptr) {
    list->AbortList();
    list->Release();
    return;
  }

  IShellLinkW* connect = MakeJumpLink(exe.c_str(), L"--connect",
                                      label_connect_.c_str());
  IShellLinkW* disconnect = MakeJumpLink(exe.c_str(), L"--disconnect",
                                         label_disconnect_.c_str());
  if (connect) {
    tasks->AddObject(connect);
    connect->Release();
  }
  if (disconnect) {
    tasks->AddObject(disconnect);
    disconnect->Release();
  }

  IObjectArray* array = nullptr;
  if (SUCCEEDED(tasks->QueryInterface(IID_PPV_ARGS(&array))) && array) {
    list->AddUserTasks(array);
    array->Release();
  }
  tasks->Release();
  list->CommitList();
  list->Release();
}

void WindowsShell::ApplyProtocolHandlers(bool enable) {
  const std::wstring exe = ExePath();
  if (exe.empty()) {
    return;
  }
  std::wstring command = L"\"";
  command += exe;
  command += L"\" \"%1\"";

  // Deletes the scheme only while it still points at this exe.
  const auto unregister = [&exe](const std::wstring& key) {
    const std::wstring command_key = key + L"\\shell\\open\\command";
    DWORD bytes = 0;
    if (RegGetValueW(HKEY_CURRENT_USER, command_key.c_str(), nullptr,
                     RRF_RT_REG_SZ, nullptr, nullptr, &bytes) == ERROR_SUCCESS &&
        bytes >= sizeof(wchar_t)) {
      std::wstring registered(bytes / sizeof(wchar_t), L'\0');
      if (RegGetValueW(HKEY_CURRENT_USER, command_key.c_str(), nullptr,
                       RRF_RT_REG_SZ, nullptr, registered.data(), &bytes) ==
              ERROR_SUCCESS &&
          registered.find(exe) != std::wstring::npos) {
        RegDeleteTreeW(HKEY_CURRENT_USER, key.c_str());
      }
    }
  };
  for (const wchar_t* scheme : kLegacySchemes) {
    unregister(std::wstring(L"Software\\Classes\\") + scheme);
  }

  for (const wchar_t* scheme : kProtocolSchemes) {
    std::wstring key = L"Software\\Classes\\";
    key += scheme;
    if (!enable) {
      unregister(key);
      continue;
    }
    HKEY hkey = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, key.c_str(), 0, nullptr, 0,
                        KEY_WRITE, nullptr, &hkey, nullptr) != ERROR_SUCCESS) {
      continue;
    }
    const std::wstring desc = std::wstring(L"URL:Thujia ") + scheme;
    RegSetValueExW(hkey, nullptr, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(desc.c_str()),
                   static_cast<DWORD>((desc.size() + 1) * sizeof(wchar_t)));
    const wchar_t empty[] = L"";
    RegSetValueExW(hkey, L"URL Protocol", 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(empty), sizeof(wchar_t));
    RegCloseKey(hkey);

    std::wstring cmd_key = key + L"\\shell\\open\\command";
    HKEY hcmd = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, cmd_key.c_str(), 0, nullptr, 0,
                        KEY_WRITE, nullptr, &hcmd, nullptr) == ERROR_SUCCESS) {
      RegSetValueExW(hcmd, nullptr, 0, REG_SZ,
                     reinterpret_cast<const BYTE*>(command.c_str()),
                     static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
      RegCloseKey(hcmd);
    }
  }
  SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
}

std::string WindowsShell::SetAutostart(bool enable) {
  ITaskService* service = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_TaskScheduler, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&service));
  if (FAILED(hr) || service == nullptr) {
    return "Task Scheduler unavailable";
  }
  VARIANT empty;
  VariantInit(&empty);
  hr = service->Connect(empty, empty, empty, empty);
  if (FAILED(hr)) {
    service->Release();
    return "Could not connect to Task Scheduler";
  }

  ITaskFolder* folder = nullptr;
  BSTR root = MakeBstr(L"\\");
  hr = service->GetFolder(root, &folder);
  SysFreeString(root);
  if (FAILED(hr) || folder == nullptr) {
    service->Release();
    return "Could not open task folder";
  }

  BSTR name = MakeBstr(kTaskName);
  if (!enable) {
    folder->DeleteTask(name, 0);
    SysFreeString(name);
    folder->Release();
    service->Release();
    return {};
  }

  ITaskDefinition* def = nullptr;
  hr = service->NewTask(0, &def);
  if (FAILED(hr) || def == nullptr) {
    SysFreeString(name);
    folder->Release();
    service->Release();
    return "Could not create task";
  }

  IPrincipal* principal = nullptr;
  if (SUCCEEDED(def->get_Principal(&principal)) && principal) {
    principal->put_RunLevel(TASK_RUNLEVEL_HIGHEST);
    principal->put_LogonType(TASK_LOGON_INTERACTIVE_TOKEN);
    principal->Release();
  }

  ITaskSettings* settings = nullptr;
  if (SUCCEEDED(def->get_Settings(&settings)) && settings) {
    settings->put_StartWhenAvailable(VARIANT_TRUE);
    settings->put_DisallowStartIfOnBatteries(VARIANT_FALSE);
    settings->put_StopIfGoingOnBatteries(VARIANT_FALSE);
    settings->put_AllowDemandStart(VARIANT_TRUE);
    settings->put_MultipleInstances(TASK_INSTANCES_IGNORE_NEW);
    BSTR unlimited = MakeBstr(L"PT0S");
    settings->put_ExecutionTimeLimit(unlimited);
    SysFreeString(unlimited);
    settings->Release();
  }

  ITriggerCollection* triggers = nullptr;
  if (SUCCEEDED(def->get_Triggers(&triggers)) && triggers) {
    ITrigger* trigger = nullptr;
    if (SUCCEEDED(triggers->Create(TASK_TRIGGER_LOGON, &trigger)) && trigger) {
      ILogonTrigger* logon = nullptr;
      if (SUCCEEDED(trigger->QueryInterface(IID_PPV_ARGS(&logon))) && logon) {
        logon->put_Enabled(VARIANT_TRUE);
        wchar_t user[256];
        DWORD user_len = 256;
        if (GetUserNameW(user, &user_len)) {
          BSTR user_b = MakeBstr(user);
          logon->put_UserId(user_b);
          SysFreeString(user_b);
        }
        logon->Release();
      }
      trigger->Release();
    }
    triggers->Release();
  }

  IActionCollection* actions = nullptr;
  if (SUCCEEDED(def->get_Actions(&actions)) && actions) {
    IAction* action = nullptr;
    if (SUCCEEDED(actions->Create(TASK_ACTION_EXEC, &action)) && action) {
      IExecAction* exec = nullptr;
      if (SUCCEEDED(action->QueryInterface(IID_PPV_ARGS(&exec))) && exec) {
        const std::wstring exe = ExePath();
        const std::wstring dir = ExeDir();
        BSTR exe_b = MakeBstr(exe.c_str());
        BSTR args_b = MakeBstr(L"--from-startup");
        BSTR dir_b = MakeBstr(dir.c_str());
        exec->put_Path(exe_b);
        exec->put_Arguments(args_b);
        exec->put_WorkingDirectory(dir_b);
        SysFreeString(exe_b);
        SysFreeString(args_b);
        SysFreeString(dir_b);
        exec->Release();
      }
      action->Release();
    }
    actions->Release();
  }

  IRegisteredTask* registered = nullptr;
  VARIANT password;
  VariantInit(&password);
  hr = folder->RegisterTaskDefinition(
      name, def, TASK_CREATE_OR_UPDATE, empty, password,
      TASK_LOGON_INTERACTIVE_TOKEN, empty, &registered);
  if (registered) {
    registered->Release();
  }
  SysFreeString(name);
  def->Release();
  folder->Release();
  service->Release();
  if (FAILED(hr)) {
    return "Could not register scheduled task";
  }
  return {};
}

bool WindowsShell::IsAutostart() const {
  ITaskService* service = nullptr;
  if (FAILED(CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&service))) ||
      service == nullptr) {
    return false;
  }
  VARIANT empty;
  VariantInit(&empty);
  if (FAILED(service->Connect(empty, empty, empty, empty))) {
    service->Release();
    return false;
  }
  ITaskFolder* folder = nullptr;
  BSTR root = MakeBstr(L"\\");
  HRESULT hr = service->GetFolder(root, &folder);
  SysFreeString(root);
  if (FAILED(hr) || folder == nullptr) {
    service->Release();
    return false;
  }
  IRegisteredTask* task = nullptr;
  BSTR name = MakeBstr(kTaskName);
  hr = folder->GetTask(name, &task);
  SysFreeString(name);
  bool found = false;
  if (SUCCEEDED(hr) && task) {
    VARIANT_BOOL enabled = VARIANT_FALSE;
    task->get_Enabled(&enabled);
    found = enabled == VARIANT_TRUE;
    task->Release();
  }
  folder->Release();
  service->Release();
  return found;
}

void WindowsShell::NotifyWindowState() {
  if (!methods_ || !window_) {
    return;
  }
  flutter::EncodableMap map;
  map[flutter::EncodableValue("maximized")] =
      flutter::EncodableValue(window_->Maximized());
  methods_->InvokeMethod(
      "onWindowState", std::make_unique<flutter::EncodableValue>(map));
}

void WindowsShell::OnMethodCall(
    const std::string& method,
    const flutter::EncodableValue* args,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (method == "takePendingAction") {
    if (pending_action_.empty()) {
      result->Success();
      return;
    }
    const flutter::EncodableValue map = PendingMap();
    pending_action_.clear();
    pending_text_.clear();
    result->Success(map);
    return;
  }
  if (method == "setCloseToTray") {
    close_to_tray_ = AsBool(args, true);
    result->Success();
    return;
  }
  if (method == "setTrayStatus") {
    tray_status_ = AsString(args);
    connecting_ = tray_status_ == "connecting";
    connected_ = tray_status_ == "connected";
    error_ = tray_status_ == "error";
    UpdateTrayTip();
    result->Success();
    return;
  }
  if (method == "setLabels") {
    const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
    if (map) {
      auto take = [&](const char* key, std::wstring& dest) {
        const std::string v = MapString(*map, key);
        if (!v.empty()) {
          dest = Utf16FromUtf8(v);
        }
      };
      take("show", label_show_);
      take("connect", label_connect_);
      take("disconnect", label_disconnect_);
      take("exit", label_exit_);
      take("tooltipConnected", tip_connected_);
      take("tooltipDisconnected", tip_disconnected_);
      take("tooltipConnecting", tip_connecting_);
      take("tooltipError", tip_error_);
      UpdateTrayTip();
      RebuildJumpList();
    }
    result->Success();
    return;
  }
  if (method == "setAutostart") {
    const std::string error = SetAutostart(AsBool(args, false));
    if (!error.empty()) {
      result->Error("autostart", error);
      return;
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method == "isAutostart") {
    result->Success(flutter::EncodableValue(IsAutostart()));
    return;
  }
  if (method == "setHotkeys") {
    if (AsBool(args, false)) {
      RegisterHotkey();
      result->Success(flutter::EncodableValue(hotkeys_enabled_));
    } else {
      UnregisterHotkey();
      result->Success(flutter::EncodableValue(true));
    }
    return;
  }
  if (method == "setProtocolHandlers") {
    ApplyProtocolHandlers(AsBool(args, true));
    result->Success();
    return;
  }
  if (method == "setWindowDark") {
    if (hwnd_) {
      Win32Window::SetDarkModeOverride(hwnd_, AsBool(args, true));
    }
    result->Success();
    return;
  }
  if (method == "showWindow") {
    RestoreWindow();
    result->Success();
    return;
  }
  if (method == "hideWindow") {
    HideWindow();
    result->Success();
    return;
  }
  if (method == "showTrayToast") {
    const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
    std::string title = "Thujia";
    std::string text;
    if (map) {
      const std::string t = MapString(*map, "title");
      if (!t.empty()) {
        title = t;
      }
      text = MapString(*map, "text");
    }
    ShowTrayToast(title, text);
    result->Success();
    return;
  }
  if (method == "wifiSnapshot") {
    const std::string ssid = CurrentWifiSsid();
    flutter::EncodableMap map;
    map[flutter::EncodableValue("onWifi")] =
        flutter::EncodableValue(!ssid.empty());
    map[flutter::EncodableValue("ssid")] = flutter::EncodableValue(ssid);
    result->Success(flutter::EncodableValue(map));
    return;
  }
  if (method == "startDrag") {
    if (window_) {
      window_->StartDrag();
    }
    result->Success();
    return;
  }
  if (method == "minimize") {
    if (window_) {
      window_->Minimize();
    }
    result->Success();
    return;
  }
  if (method == "toggleMaximize") {
    if (window_) {
      window_->ToggleMaximize();
      NotifyWindowState();
    }
    result->Success();
    return;
  }
  if (method == "isMaximized") {
    result->Success(flutter::EncodableValue(window_ && window_->Maximized()));
    return;
  }
  if (method == "closeWindow") {
    if (hwnd_) {
      PostMessageW(hwnd_, WM_CLOSE, 0, 0);
    }
    result->Success();
    return;
  }
  if (method == "confirmQuit") {
    ForceQuit();
    result->Success();
    return;
  }
  if (method == "adoptProcess") {
    int64_t pid = 0;
    if (args != nullptr) {
      if (const auto* i32 = std::get_if<int32_t>(args)) {
        pid = *i32;
      } else if (const auto* i64 = std::get_if<int64_t>(args)) {
        pid = *i64;
      }
    }
    const bool ok = pid > 0 && pid <= 0xFFFFFFFFLL &&
                    AdoptProcess(static_cast<DWORD>(pid));
    result->Success(flutter::EncodableValue(ok));
    return;
  }
  if (method == "isElevated") {
    result->Success(flutter::EncodableValue(IsProcessElevated()));
    return;
  }
  if (method == "restartAsAdmin") {
    bool connect = true;
    if (const auto* map =
            args ? std::get_if<flutter::EncodableMap>(args) : nullptr) {
      const auto it = map->find(flutter::EncodableValue("connect"));
      if (it != map->end()) {
        connect = AsBool(&it->second, true);
      }
    } else {
      connect = AsBool(args, true);
    }
    const bool launched = RestartAsAdmin(connect);
    result->Success(flutter::EncodableValue(launched));
    if (launched) {
      ForceQuit();
    }
    return;
  }
  if (method == "isFromStartup") {
    result->Success(flutter::EncodableValue(start_hidden_));
    return;
  }
  if (method == "openFolder") {
    OpenFolder(AsString(args));
    result->Success();
    return;
  }
  if (method == "openUri") {
    const std::string uri = AsString(args);
    if (uri.rfind("https://", 0) != 0 && uri.rfind("http://", 0) != 0) {
      result->Error("invalid_url", "Expected an HTTP(S) URL");
      return;
    }
    const std::wstring wide = Utf16FromUtf8(uri);
    const auto status = reinterpret_cast<INT_PTR>(ShellExecuteW(
        nullptr, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
    if (status <= 32) {
      result->Error("open_failed", "Windows could not open the URL");
      return;
    }
    result->Success();
    return;
  }
  if (method == "revealFile") {
    RevealFile(AsString(args));
    result->Success();
    return;
  }
  result->NotImplemented();
}
