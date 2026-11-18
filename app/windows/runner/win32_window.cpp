#include "win32_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter_windows.h>
#include <windowsx.h>

#include <optional>

#include "resource.h"

namespace {

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif
#ifndef DWMSBT_NONE
#define DWMSBT_NONE 1
#endif
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_COLOR_NONE
#define DWMWA_COLOR_NONE 0xFFFFFFFE
#endif
#ifndef WM_NCUAHDRAWCAPTION
#define WM_NCUAHDRAWCAPTION 0x00AE
#endif
#ifndef WM_NCUAHDRAWFRAME
#define WM_NCUAHDRAWFRAME 0x00AF
#endif

std::optional<bool> g_dark_override;

constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

int DipToPx(HWND hwnd, int dip) {
  const UINT dpi = GetDpiForWindow(hwnd);
  return MulDiv(dip, static_cast<int>(dpi), 96);
}

SIZE MinWindowPx(HWND hwnd) {
  return {DipToPx(hwnd, kMinWindowWidthDip), DipToPx(hwnd, kMinWindowHeightDip)};
}

LRESULT CaptionHitTest(HWND hwnd, LPARAM lparam) {
  POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  ScreenToClient(hwnd, &pt);
  RECT rc{};
  GetClientRect(hwnd, &rc);
  const int border = DipToPx(hwnd, 8);
  const int caption = DipToPx(hwnd, 40);
  const int buttons = DipToPx(hwnd, 138);
  const bool maxed = IsZoomed(hwnd) != 0;

  if (!maxed) {
    const bool top = pt.y < border;
    const bool bottom = pt.y >= rc.bottom - border;
    const bool left = pt.x < border;
    const bool right = pt.x >= rc.right - border;
    if (top && left) return HTTOPLEFT;
    if (top && right) return HTTOPRIGHT;
    if (bottom && left) return HTBOTTOMLEFT;
    if (bottom && right) return HTBOTTOMRIGHT;
    if (top) return HTTOP;
    if (bottom) return HTBOTTOM;
    if (left) return HTLEFT;
    if (right) return HTRIGHT;
  }
  if (pt.y >= 0 && pt.y < caption && pt.x >= 0 && pt.x < rc.right - buttons) {
    return HTCAPTION;
  }
  return HTCLIENT;
}

LPCWSTR CursorForHit(LRESULT hit) {
  switch (hit) {
    case HTLEFT:
    case HTRIGHT:
      return IDC_SIZEWE;
    case HTTOP:
    case HTBOTTOM:
      return IDC_SIZENS;
    case HTTOPLEFT:
    case HTBOTTOMRIGHT:
      return IDC_SIZENWSE;
    case HTTOPRIGHT:
    case HTBOTTOMLEFT:
      return IDC_SIZENESW;
    default:
      return IDC_ARROW;
  }
}

bool IsSizeHit(LRESULT hit) {
  switch (hit) {
    case HTLEFT:
    case HTRIGHT:
    case HTTOP:
    case HTBOTTOM:
    case HTTOPLEFT:
    case HTTOPRIGHT:
    case HTBOTTOMLEFT:
    case HTBOTTOMRIGHT:
      return true;
    default:
      return false;
  }
}

void PumpMouseLoop() {
  MSG msg{};
  while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
    if (msg.message == WM_QUIT) {
      PostQuitMessage(static_cast<int>(msg.wParam));
      return;
    }
    const bool mouse =
        (msg.message >= WM_MOUSEFIRST && msg.message <= WM_MOUSELAST) ||
        (msg.message >= WM_NCMOUSEMOVE && msg.message <= WM_NCXBUTTONDBLCLK);
    if (mouse) {
      continue;
    }
    TranslateMessage(&msg);
    DispatchMessage(&msg);
  }
  MsgWaitForMultipleObjects(0, nullptr, FALSE, 8, QS_ALLINPUT);
}

void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  const wchar_t* GetWindowClass();
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;
  static WindowClassRegistrar* instance_;
  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kThujiaWindowClass;
    window_class.style = CS_DBLCLKS;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground =
        reinterpret_cast<HBRUSH>(GetStockObject(NULL_BRUSH));
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kThujiaWindowClass;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kThujiaWindowClass, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() { ++g_active_window_count; }

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title, const Point& origin,
                         const Size& size) {
  Destroy();

  INITCOMMONCONTROLSEX icc{sizeof(icc), ICC_WIN95_CLASSES};
  InitCommonControlsEx(&icc);

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(),
      WS_POPUP | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU |
          WS_CLIPCHILDREN,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);
  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

void Win32Window::Hide() {
  if (window_handle_) {
    ShowWindow(window_handle_, SW_HIDE);
  }
}

void Win32Window::Restore() {
  if (!window_handle_) {
    return;
  }
  ShowWindow(window_handle_, SW_RESTORE);
  SetForegroundWindow(window_handle_);
  BringWindowToTop(window_handle_);
}

void Win32Window::Minimize() {
  if (window_handle_) {
    ShowWindow(window_handle_, SW_MINIMIZE);
  }
}

void Win32Window::ToggleMaximize() {
  if (!window_handle_) {
    return;
  }
  ShowWindow(window_handle_,
             IsZoomed(window_handle_) ? SW_RESTORE : SW_MAXIMIZE);
}

bool Win32Window::Maximized() const {
  return window_handle_ != nullptr && IsZoomed(window_handle_);
}

void Win32Window::SetDarkModeOverride(HWND window, bool dark) {
  g_dark_override = dark;
  if (window) {
    UpdateTheme(window);
  }
}

LRESULT CALLBACK Win32Window::WndProc(HWND const window, UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));
    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }
  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT Win32Window::MessageHandler(HWND hwnd, UINT const message,
                                    WPARAM const wparam,
                                    LPARAM const lparam) noexcept {
  switch (message) {
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      const SIZE min = MinWindowPx(hwnd);
      info->ptMinTrackSize.x = min.cx;
      info->ptMinTrackSize.y = min.cy;
      return 0;
    }

    case WM_NCCALCSIZE:
      if (wparam) {
        if (IsZoomed(hwnd)) {
          MONITORINFO info{sizeof(info)};
          GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST),
                         &info);
          reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0] = info.rcWork;
        }
      }
      return 0;

    case WM_NCPAINT:
    case WM_NCUAHDRAWCAPTION:
    case WM_NCUAHDRAWFRAME:
    case WM_NCMOUSEMOVE:
    case WM_NCMOUSELEAVE:
      return 0;

    case WM_NCACTIVATE:
      return DefWindowProc(hwnd, message, wparam, static_cast<LPARAM>(-1));

    case WM_ERASEBKGND:
      return 1;

    case WM_NCHITTEST:
      return CaptionHitTest(hwnd, lparam);

    case WM_NCLBUTTONDBLCLK:
      if (wparam == HTCAPTION) {
        ToggleMaximize();
        return 0;
      }
      break;

    case WM_SYSCOMMAND:
      if ((wparam & 0xFFF0) == SC_MOVE || (wparam & 0xFFF0) == SC_SIZE) {
        return DefWindowProc(hwnd, message, wparam, lparam);
      }
      break;

    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto* newRectSize = reinterpret_cast<RECT*>(lparam);
      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top,
                   newRectSize->right - newRectSize->left,
                   newRectSize->bottom - newRectSize->top,
                   SWP_NOZORDER | SWP_NOACTIVATE);
      return 0;
    }

    case WM_SIZE:
      LayoutChild();
      RefreshChildSubclass();
      return 0;

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::StartDrag() {
  HWND hwnd = window_handle_;
  if (!hwnd || !IsWindow(hwnd) || IsIconic(hwnd)) {
    return;
  }
  ReleaseCapture();
  POINT grab{};
  GetCursorPos(&grab);
  RECT frame{};
  GetWindowRect(hwnd, &frame);
  int hot_x = grab.x - frame.left;
  int hot_y = grab.y - frame.top;

  if (IsZoomed(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
    GetWindowRect(hwnd, &frame);
    hot_x = (frame.right - frame.left) / 2;
    if (hot_y > 48) {
      hot_y = 24;
    }
    SetWindowPos(hwnd, nullptr, grab.x - hot_x, grab.y - hot_y, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }

  while ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0) {
    POINT cur{};
    GetCursorPos(&cur);
    SetWindowPos(hwnd, nullptr, cur.x - hot_x, cur.y - hot_y, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    PumpMouseLoop();
  }
}

void Win32Window::StartSize(LRESULT hit) {
  HWND hwnd = window_handle_;
  if (!hwnd || !IsWindow(hwnd) || IsIconic(hwnd) || IsZoomed(hwnd)) {
    return;
  }
  if (!IsSizeHit(hit)) {
    return;
  }
  ReleaseCapture();
  POINT grab{};
  GetCursorPos(&grab);
  RECT start{};
  GetWindowRect(hwnd, &start);
  const SIZE min = MinWindowPx(hwnd);
  const int min_w = min.cx;
  const int min_h = min.cy;

  while ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0) {
    POINT cur{};
    GetCursorPos(&cur);
    const int dx = cur.x - grab.x;
    const int dy = cur.y - grab.y;
    RECT next = start;
    if (hit == HTLEFT || hit == HTTOPLEFT || hit == HTBOTTOMLEFT) {
      next.left += dx;
    }
    if (hit == HTRIGHT || hit == HTTOPRIGHT || hit == HTBOTTOMRIGHT) {
      next.right += dx;
    }
    if (hit == HTTOP || hit == HTTOPLEFT || hit == HTTOPRIGHT) {
      next.top += dy;
    }
    if (hit == HTBOTTOM || hit == HTBOTTOMLEFT || hit == HTBOTTOMRIGHT) {
      next.bottom += dy;
    }
    int w = next.right - next.left;
    int h = next.bottom - next.top;
    if (w < min_w) {
      if (hit == HTLEFT || hit == HTTOPLEFT || hit == HTBOTTOMLEFT) {
        next.left = next.right - min_w;
      } else {
        next.right = next.left + min_w;
      }
      w = min_w;
    }
    if (h < min_h) {
      if (hit == HTTOP || hit == HTTOPLEFT || hit == HTTOPRIGHT) {
        next.top = next.bottom - min_h;
      } else {
        next.bottom = next.top + min_h;
      }
      h = min_h;
    }
    SetWindowPos(hwnd, nullptr, next.left, next.top, w, h,
                 SWP_NOZORDER | SWP_NOACTIVATE);
    PumpMouseLoop();
  }
}

void Win32Window::LayoutChild() {
  if (!window_handle_ || !child_content_) {
    return;
  }
  RECT rect = GetClientArea();
  MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
             rect.bottom - rect.top, FALSE);
}

void Win32Window::Destroy() {
  OnDestroy();
  if (child_content_) {
    RemoveWindowSubclass(child_content_, ChildSubclassProc, 1);
    EnumChildWindows(child_content_, UnhookDescendants, 0);
  }
  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(GetWindowLongPtr(window, GWLP_USERDATA));
}

LRESULT CALLBACK Win32Window::ChildSubclassProc(HWND window, UINT message,
                                                WPARAM wparam, LPARAM lparam,
                                                UINT_PTR /*id*/,
                                                DWORD_PTR ref) {
  auto* self = reinterpret_cast<Win32Window*>(ref);
  HWND root = self ? self->GetHandle() : nullptr;
  if (!self || !root) {
    return DefSubclassProc(window, message, wparam, lparam);
  }

  if (message == WM_NCHITTEST) {
    const LRESULT hit = CaptionHitTest(root, lparam);
    if (hit != HTCLIENT) {
      return hit;
    }
  }

  if (message == WM_SETCURSOR) {
    POINT pt{};
    GetCursorPos(&pt);
    const LRESULT hit = CaptionHitTest(root, MAKELPARAM(pt.x, pt.y));
    if (hit != HTCLIENT) {
      SetCursor(LoadCursor(nullptr, CursorForHit(hit)));
      return TRUE;
    }
  }

  if (message == WM_NCLBUTTONDOWN) {
    if (wparam == HTCAPTION) {
      self->StartDrag();
      return 0;
    }
    if (IsSizeHit(static_cast<LRESULT>(wparam))) {
      self->StartSize(static_cast<LRESULT>(wparam));
      return 0;
    }
  }

  if (message == WM_LBUTTONDOWN) {
    POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ClientToScreen(window, &pt);
    const LRESULT hit = CaptionHitTest(root, MAKELPARAM(pt.x, pt.y));
    if (hit == HTCAPTION) {
      self->StartDrag();
      return 0;
    }
    if (IsSizeHit(hit)) {
      self->StartSize(hit);
      return 0;
    }
  }

  if (message == WM_NCLBUTTONDBLCLK && wparam == HTCAPTION) {
    self->ToggleMaximize();
    return 0;
  }
  if (message == WM_LBUTTONDBLCLK) {
    POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
    ClientToScreen(window, &pt);
    if (CaptionHitTest(root, MAKELPARAM(pt.x, pt.y)) == HTCAPTION) {
      self->ToggleMaximize();
      return 0;
    }
  }

  return DefSubclassProc(window, message, wparam, lparam);
}

void Win32Window::HookChildHitTest(HWND content) {
  if (!content) {
    return;
  }
  SetWindowSubclass(content, ChildSubclassProc, 1,
                    reinterpret_cast<DWORD_PTR>(this));
}

BOOL CALLBACK Win32Window::HookDescendants(HWND child, LPARAM lparam) {
  reinterpret_cast<Win32Window*>(lparam)->HookChildHitTest(child);
  return TRUE;
}

BOOL CALLBACK Win32Window::UnhookDescendants(HWND child, LPARAM) {
  RemoveWindowSubclass(child, Win32Window::ChildSubclassProc, 1);
  return TRUE;
}

void Win32Window::RefreshChildSubclass() {
  if (!child_content_) {
    return;
  }
  HookChildHitTest(child_content_);
  EnumChildWindows(child_content_, HookDescendants,
                   reinterpret_cast<LPARAM>(this));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  LayoutChild();
  RefreshChildSubclass();
  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() { return window_handle_; }

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() { return true; }

void Win32Window::OnDestroy() {}

void Win32Window::UpdateTheme(HWND const window) {
  BOOL enable_dark_mode = FALSE;
  if (g_dark_override.has_value()) {
    enable_dark_mode = g_dark_override.value() ? TRUE : FALSE;
  } else {
    DWORD light_mode = 1;
    DWORD light_mode_size = sizeof(light_mode);
    const LSTATUS result =
        RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                    kGetPreferredBrightnessRegValue, RRF_RT_REG_DWORD, nullptr,
                    &light_mode, &light_mode_size);
    if (result == ERROR_SUCCESS) {
      enable_dark_mode = light_mode == 0;
    }
  }
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE, &enable_dark_mode,
                        sizeof(enable_dark_mode));
  const int backdrop = DWMSBT_NONE;
  DwmSetWindowAttribute(window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop,
                        sizeof(backdrop));
  const int corners = DWMWCP_ROUND;
  DwmSetWindowAttribute(window, DWMWA_WINDOW_CORNER_PREFERENCE, &corners,
                        sizeof(corners));
  // Hide the Win11 hover/focus border so it cannot flash.
  const COLORREF none = DWMWA_COLOR_NONE;
  DwmSetWindowAttribute(window, DWMWA_BORDER_COLOR, &none, sizeof(none));
  const COLORREF caption =
      enable_dark_mode ? RGB(0x14, 0x16, 0x14) : RGB(0xF5, 0xF5, 0xF5);
  DwmSetWindowAttribute(window, DWMWA_CAPTION_COLOR, &caption, sizeof(caption));
  const MARGINS margins = {0, 0, 0, 0};
  DwmExtendFrameIntoClientArea(window, &margins);
}
