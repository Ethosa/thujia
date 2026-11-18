#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

inline constexpr wchar_t kThujiaWindowClass[] = L"THUJIA_WIN32_WINDOW";
inline constexpr int kMinWindowWidthDip = 960;
inline constexpr int kMinWindowHeightDip = 640;

class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  bool Show();
  void Hide();
  void Restore();
  void Minimize();
  void ToggleMaximize();
  bool Maximized() const;

  static void SetDarkModeOverride(HWND window, bool dark);

  void Destroy();
  void SetChildContent(HWND content);
  void RefreshChildSubclass();
  void StartDrag();
  void StartSize(LRESULT hit);

  HWND GetHandle();
  void SetQuitOnClose(bool quit_on_close);
  RECT GetClientArea();

 protected:
  virtual LRESULT MessageHandler(HWND window, UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;
  virtual bool OnCreate();
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  static LRESULT CALLBACK WndProc(HWND const window, UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  static LRESULT CALLBACK ChildSubclassProc(HWND window, UINT message,
                                            WPARAM wparam, LPARAM lparam,
                                            UINT_PTR id, DWORD_PTR ref);

  static BOOL CALLBACK HookDescendants(HWND child, LPARAM lparam);
  static BOOL CALLBACK UnhookDescendants(HWND child, LPARAM lparam);

  void HookChildHitTest(HWND content);
  void LayoutChild();

  static Win32Window* GetThisFromHandle(HWND const window) noexcept;
  static void UpdateTheme(HWND const window);

  bool quit_on_close_ = false;
  HWND window_handle_ = nullptr;
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
