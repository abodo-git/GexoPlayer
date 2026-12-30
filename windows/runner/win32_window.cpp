#include "win32_window.h"

#include <dwmapi.h>
#include <cstdio>
#include <cstdlib>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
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

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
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
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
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

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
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

namespace {

// A message of our own: the deferred half of the zoomed-window clamp, so the
// clamp lands after the shell has finished placing the window.
constexpr UINT kClampZoomedMessage = WM_APP + 0x51;

// A line per window message that matters to the maximise question, in a file
// the verification driver prints. Compiled in on purpose: the maximised rect
// on a headless runner is the one thing that cannot be reasoned about from
// here, and a line saying which path ran is worth more than another guess.
void GxTrace(const char* what, HWND hwnd) {
  const char* temp = getenv("TEMP");
  if (temp == nullptr) {
    return;
  }
  char path[MAX_PATH];
  snprintf(path, MAX_PATH, "%s\\gx-clamp.log", temp);
  FILE* f = nullptr;
  if (fopen_s(&f, path, "a") != 0 || f == nullptr) {
    return;
  }
  RECT r{};
  GetWindowRect(hwnd, &r);
  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(MONITORINFO);
  GetMonitorInfo(monitor, &mi);
  fprintf(f, "%s zoomed=%d style=0x%08lx rect=%ld,%ld..%ld,%ld work=%ld,%ld..%ld,%ld\n",
          what, IsZoomed(hwnd) ? 1 : 0,
          static_cast<unsigned long>(GetWindowLongPtr(hwnd, GWL_STYLE)), r.left,
          r.top, r.right, r.bottom, mi.rcWork.left, mi.rcWork.top,
          mi.rcWork.right, mi.rcWork.bottom);
  fclose(f);
}

// Put a zoomed window inside the monitor's work area, so its bottom row is
// above the taskbar instead of behind it. The window stays zoomed, so restore
// still returns it to the size it had before.
void ClampZoomedWindow(HWND hwnd) {
  static bool clamping = false;
  if (!IsZoomed(hwnd) || clamping) {
    return;
  }
  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO monitor_info{};
  monitor_info.cbSize = sizeof(MONITORINFO);
  RECT window_rect{};
  if (!GetMonitorInfo(monitor, &monitor_info) ||
      !GetWindowRect(hwnd, &window_rect)) {
    return;
  }
  const RECT& work = monitor_info.rcWork;
  if (window_rect.left == work.left && window_rect.top == work.top &&
      window_rect.right == work.right && window_rect.bottom == work.bottom) {
    return;
  }
  clamping = true;
  GxTrace("GX before clamp", hwnd);
  SetWindowPos(hwnd, nullptr, work.left, work.top, work.right - work.left,
               work.bottom - work.top, SWP_NOZORDER | SWP_NOACTIVATE);
  GxTrace("GX after clamp", hwnd);
  clamping = false;
}

}  // namespace

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    // Maximising a borderless window covers the whole monitor, taskbar and all,
    // and WM_GETMINMAXINFO does not stop it: that message's maximum size is
    // honoured for overlapped windows, and this one is a popup. So the default
    // maximise happens and the window is then put inside the work area, which
    // leaves it zoomed - IsZoomed true, the restore the same as ever - with its
    // bottom row above the taskbar instead of behind it.
    case WM_SYSCOMMAND: {
      if ((wparam & 0xFFF0) == SC_MAXIMIZE) {
        GxTrace("GX syscommand maximize", hwnd);
        LRESULT result = DefWindowProc(window_handle_, message, wparam, lparam);
        HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        MONITORINFO monitor_info{};
        monitor_info.cbSize = sizeof(MONITORINFO);
        if (GetMonitorInfo(monitor, &monitor_info)) {
          const RECT& work = monitor_info.rcWork;
          SetWindowPos(hwnd, nullptr, work.left, work.top,
                       work.right - work.left, work.bottom - work.top,
                       SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
        }
        return result;
      }
      break;
    }

    // A borderless window is not laid out by the shell the way a framed one
    // is: maximised, it covers the whole monitor and the taskbar is drawn over
    // its bottom - which is exactly where the transport bar lives. The
    // maximised rect is the monitor's work area instead, asked for each time
    // the shell asks, so a taskbar that has been moved to another edge or
    // resized is answered with the work area as it is now.
    case WM_GETMINMAXINFO: {
      GxTrace("GX getminmaxinfo", hwnd);
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO monitor_info{};
      monitor_info.cbSize = sizeof(MONITORINFO);
      if (GetMonitorInfo(monitor, &monitor_info)) {
        const RECT& work = monitor_info.rcWork;
        const RECT& full = monitor_info.rcMonitor;
        info->ptMaxPosition.x = work.left - full.left;
        info->ptMaxPosition.y = work.top - full.top;
        info->ptMaxSize.x = work.right - work.left;
        info->ptMaxSize.y = work.bottom - work.top;
      }
      return 0;
    }

    // The taskbar moved, was resized, or started auto-hiding while the window
    // was already maximised. A framed window is re-laid-out by the shell; this
    // one is not, so it is put back inside the work area here. An auto-hiding
    // taskbar reports the whole monitor, which is the right answer: nothing is
    // being kept from the window.
    case WM_SETTINGCHANGE:
    case WM_DISPLAYCHANGE: {
      if (IsZoomed(hwnd)) {
        HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        MONITORINFO monitor_info{};
        monitor_info.cbSize = sizeof(MONITORINFO);
        if (GetMonitorInfo(monitor, &monitor_info)) {
          const RECT& work = monitor_info.rcWork;
          SetWindowPos(hwnd, nullptr, work.left, work.top,
                       work.right - work.left, work.bottom - work.top,
                       SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
        }
      }
      break;
    }

    case WM_SIZE: {
      // A borderless window maximised by ShowWindow(SW_MAXIMIZE) - which is how
      // the window manager asks - covers the whole monitor, taskbar and all,
      // and neither WM_GETMINMAXINFO nor WM_SYSCOMMAND is consulted on the way:
      // this one is a popup, and the message never arrives. So every size is
      // checked: while the window is zoomed it is held inside the work area,
      // and it stays zoomed, so restore is unchanged.
      GxTrace("GX size", hwnd);
      ClampZoomedWindow(hwnd);
      // ShowWindow applies its own final placement after this message returns,
      // so the clamp is asked for once more from the message queue, where it is
      // the last word on the size.
      if (IsZoomed(hwnd)) {
        PostMessage(hwnd, kClampZoomedMessage, 0, 0);
      }
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case kClampZoomedMessage: {
      GxTrace("GX posted clamp", hwnd);
      ClampZoomedWindow(hwnd);
      return 0;
    }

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

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
