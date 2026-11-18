#ifndef RUNNER_WINDOWS_SHELL_H_
#define RUNNER_WINDOWS_SHELL_H_

#include <windows.h>
#include <shellapi.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_sink.h>
#include <flutter/method_channel.h>
#include <flutter/method_result.h>

#include <deque>
#include <memory>
#include <mutex>
#include <string>

class Win32Window;

namespace flutter {
class BinaryMessenger;
}  // namespace flutter

class WindowsShell {
 public:
  static WindowsShell& Instance();

  void SetAppUserModelId();
  // Returns false if another instance is already running (this process
  // forwarded the command line and should exit).
  bool TryBecomeSingleton();
  void ConsumeCommandLine(const wchar_t* command_line);

  void Bind(Win32Window* window, flutter::BinaryMessenger* messenger);
  void Shutdown();

  bool start_hidden() const { return start_hidden_; }

  // Returns true if the message was consumed.
  bool HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam,
                     LRESULT* result);

 private:
  WindowsShell();
  ~WindowsShell();

  WindowsShell(const WindowsShell&) = delete;
  WindowsShell& operator=(const WindowsShell&) = delete;
  WindowsShell(WindowsShell&&) = delete;
  WindowsShell& operator=(WindowsShell&&) = delete;

  void ParseCommandLine(const wchar_t* command_line, bool from_other_instance);
  void OfferAction(const std::string& action, const std::string& text);
  flutter::EncodableValue PendingMap() const;
  void FlushPendingToSink();
  void RestoreWindow();
  void HideWindow();
  void RequestQuit();
  void ForceQuit();
  void ReleaseInstanceMutex();
  void StartForwardServer();
  void DrainForwarded();
  bool AdoptProcess(DWORD pid);
  bool RestartAsAdmin(bool connect);
  NOTIFYICONDATAW TrayIconData(UINT extra_flags) const;
  void PurgeTrayIcon();
  void AddTrayIcon();
  void RemoveTrayIcon();
  void UpdateTrayTip();
  void ShowTrayToast(const std::string& title, const std::string& text);
  void OpenFolder(const std::string& path);
  void RevealFile(const std::string& path);
  void ShowTrayMenu();
  void RegisterHotkey();
  void UnregisterHotkey();
  void RebuildJumpList();
  void ApplyProtocolHandlers(bool enable);
  std::string SetAutostart(bool enable);
  bool IsAutostart() const;
  void NotifyWindowState();
  void OnMethodCall(
      const std::string& method,
      const flutter::EncodableValue* args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HANDLE mutex_ = nullptr;
  // Kill-on-close job for cores/sidecars: they die with this process, even
  // on a crash. Never closed explicitly; the OS closes it at exit.
  HANDLE job_ = nullptr;
  bool forward_started_ = false;
  std::mutex forward_mutex_;
  std::deque<std::wstring> forwarded_;
  UINT forward_msg_ = WM_APP + 2;
  Win32Window* window_ = nullptr;
  HWND hwnd_ = nullptr;
  UINT tray_callback_ = WM_APP + 1;
  UINT taskbar_created_ = 0;
  UINT quit_timer_id_ = 1;
  bool start_hidden_ = false;
  bool close_to_tray_ = true;
  bool hotkeys_enabled_ = false;
  bool quitting_ = false;
  bool connected_ = false;
  bool connecting_ = false;
  bool error_ = false;
  bool tray_added_ = false;
  std::string pending_action_;
  std::string pending_text_;
  std::string tray_status_ = "disconnected";
  std::wstring label_show_ = L"Показать";
  std::wstring label_connect_ = L"Подключить";
  std::wstring label_disconnect_ = L"Отключить";
  std::wstring label_exit_ = L"Выход";
  std::wstring tip_connected_ = L"Thujia — подключено";
  std::wstring tip_disconnected_ = L"Thujia — не подключено";
  std::wstring tip_connecting_ = L"Thujia — подключение…";
  std::wstring tip_error_ = L"Thujia — ошибка";

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> methods_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> events_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> pending_sink_;
};

#endif  // RUNNER_WINDOWS_SHELL_H_
