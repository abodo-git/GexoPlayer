#include "tray_menu.h"

#include <windowsx.h>

#include <algorithm>

namespace {

constexpr const wchar_t kClassName[] = L"GxTrayMenuWindow";
constexpr UINT_PTR kCloseTimer = 0x47584D31;  // 'GXM1'

int Scale(int value, int percent) {
  return static_cast<int>(value * percent / 100.0 + 0.5);
}

}  // namespace

HWND TrayMenu::window_ = nullptr;
std::vector<GxTrayMenuRow> TrayMenu::rows_;
GxTrayMenuStyle TrayMenu::style_;
TrayMenu::Selected TrayMenu::on_selected_;
HHOOK TrayMenu::keyboard_hook_ = nullptr;
int TrayMenu::hover_ = -1;
int TrayMenu::row_height_ = 34;
int TrayMenu::divider_height_ = 9;
int TrayMenu::padding_ = 8;
int TrayMenu::icon_width_ = 26;
HFONT TrayMenu::text_font_ = nullptr;
HFONT TrayMenu::glyph_font_ = nullptr;

bool TrayMenu::visible() { return window_ != nullptr; }

bool TrayMenu::Show(HWND owner, std::vector<GxTrayMenuRow> rows,
                    GxTrayMenuStyle style, Selected on_selected) {
  Hide();
  if (rows.empty()) return false;

  rows_ = std::move(rows);
  style_ = style;
  on_selected_ = std::move(on_selected);
  hover_ = -1;

  row_height_ = Scale(34, style_.text_scale_percent);
  divider_height_ = Scale(9, style_.text_scale_percent);
  padding_ = Scale(8, style_.text_scale_percent);
  icon_width_ = Scale(26, style_.text_scale_percent);

  WNDCLASSEXW wc = {};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.lpfnWndProc = WndProc;
  wc.hInstance = GetModuleHandle(nullptr);
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.lpszClassName = kClassName;
  // Registering twice is not an error: the class lives for the process.
  RegisterClassExW(&wc);

  HDC screen = GetDC(nullptr);
  int dpi = screen ? GetDeviceCaps(screen, LOGPIXELSY) : 96;
  if (screen) ReleaseDC(nullptr, screen);

  if (text_font_) DeleteObject(text_font_);
  if (glyph_font_) DeleteObject(glyph_font_);
  int text_height = -MulDiv(Scale(13, style_.text_scale_percent), dpi, 72);
  text_font_ = CreateFontW(text_height, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                           DEFAULT_CHARSET, OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS,
                           CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
                           L"Segoe UI");
  glyph_font_ = CreateFontW(text_height, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                            DEFAULT_CHARSET, OUT_TT_PRECIS,
                            CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                            DEFAULT_PITCH | FF_DONTCARE,
                            L"Segoe MDL2 Assets");

  // The widest row decides the width, measured with the font it will be drawn
  // in rather than guessed from the character count.
  HDC dc = GetDC(nullptr);
  int text_width = 0;
  if (dc) {
    HGDIOBJ previous = SelectObject(dc, text_font_);
    for (const auto& row : rows_) {
      SIZE size = {};
      GetTextExtentPoint32W(dc, row.label.c_str(),
                            static_cast<int>(row.label.size()), &size);
      text_width = std::max<int>(text_width, size.cx);
    }
    SelectObject(dc, previous);
    ReleaseDC(nullptr, dc);
  }
  int height = padding_ * 2;
  for (const auto& row : rows_) {
    height += row_height_;
    if (row.divider_before) height += divider_height_;
  }
  int width = text_width + padding_ * 2 + icon_width_ + Scale(24, style_.text_scale_percent);
  width = std::max(width, Scale(180, style_.text_scale_percent));

  // Placed at the cursor, which is on the tray icon, and kept inside the work
  // area: a menu that runs off the edge of the screen is a menu whose last rows
  // cannot be clicked, and the taskbar is on whichever edge the person put it.
  POINT cursor = {};
  GetCursorPos(&cursor);
  HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info = {};
  info.cbSize = sizeof(MONITORINFO);
  if (!GetMonitorInfo(monitor, &info)) {
    info.rcWork = RECT{0, 0, GetSystemMetrics(SM_CXSCREEN),
                       GetSystemMetrics(SM_CYSCREEN)};
  }
  // A margin on every side, the same on all four: a menu flush against the
  // screen edge loses its rounded corner on that side and reads as cut off.
  const int margin = Scale(8, style_.text_scale_percent);
  const RECT limits = {
      info.rcWork.left + margin,
      info.rcWork.top + margin,
      info.rcWork.right - margin,
      info.rcWork.bottom - margin,
  };
  int x = cursor.x;
  int y = cursor.y - height - margin;
  // Above the cursor when there is room (the taskbar is usually at the bottom),
  // below it when there is not.
  if (y < limits.top) y = cursor.y + margin;
  if (x + width > limits.right) x = limits.right - width;
  if (y + height > limits.bottom) y = limits.bottom - height;
  x = std::max<int>(x, limits.left);
  y = std::max<int>(y, limits.top);

  HWND hwnd = CreateWindowExW(
      WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST, kClassName, L"",
      WS_POPUP, x, y, width, height, owner, nullptr, GetModuleHandle(nullptr),
      nullptr);
  if (!hwnd) {
    Hide();
    return false;
  }
  window_ = hwnd;

  // Rounded corners, which a system menu cannot have. The region is the shape
  // of the window: everything outside it is not the window at all.
  HRGN region = CreateRoundRectRgn(0, 0, width + 1, height + 1,
                                   Scale(12, style_.text_scale_percent),
                                   Scale(12, style_.text_scale_percent));
  if (region) SetWindowRgn(hwnd, region, FALSE);

  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  SetWindowPos(hwnd, HWND_TOPMOST, x, y, width, height,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  InvalidateRect(hwnd, nullptr, TRUE);
  // The mouse capture is how a click anywhere else closes it: the click arrives
  // here instead of at the window underneath, which is what a menu does.
  SetCapture(hwnd);

  keyboard_hook_ = SetWindowsHookExW(WH_KEYBOARD_LL, KeyboardProc,
                                     GetModuleHandle(nullptr), 0);
  return true;
}

void TrayMenu::Hide() {
  if (keyboard_hook_) {
    UnhookWindowsHookEx(keyboard_hook_);
    keyboard_hook_ = nullptr;
  }
  HWND hwnd = window_;
  window_ = nullptr;
  if (hwnd) {
    if (GetCapture() == hwnd) ReleaseCapture();
    KillTimer(hwnd, kCloseTimer);
    DestroyWindow(hwnd);
  }
  if (text_font_) {
    DeleteObject(text_font_);
    text_font_ = nullptr;
  }
  if (glyph_font_) {
    DeleteObject(glyph_font_);
    glyph_font_ = nullptr;
  }
  rows_.clear();
  on_selected_ = nullptr;
  hover_ = -1;
}

LRESULT CALLBACK TrayMenu::KeyboardProc(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION && (wparam == WM_KEYDOWN || wparam == WM_SYSKEYDOWN)) {
    const KBDLLHOOKSTRUCT* key =
        reinterpret_cast<const KBDLLHOOKSTRUCT*>(lparam);
    if (key && key->vkCode == VK_ESCAPE) {
      Hide();
      return 1;
    }
  }
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

LRESULT CALLBACK TrayMenu::WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                   LPARAM lparam) {
  switch (message) {
    case WM_MOUSEACTIVATE:
      // Never take the foreground: a menu that steals focus from another app
      // interrupts whatever was being typed.
      return MA_NOACTIVATE;

    case WM_PAINT: {
      PAINTSTRUCT ps = {};
      HDC dc = BeginPaint(hwnd, &ps);
      RECT client = {};
      GetClientRect(hwnd, &client);
      HBRUSH background = CreateSolidBrush(style_.background);
      FillRect(dc, &client, background);
      DeleteObject(background);
      SetBkMode(dc, TRANSPARENT);

      int y = padding_;
      for (size_t i = 0; i < rows_.size(); i++) {
        const auto& row = rows_[i];
        if (row.divider_before) {
          RECT line = {padding_, y + divider_height_ / 2,
                       client.right - padding_, y + divider_height_ / 2 + 1};
          HBRUSH brush = CreateSolidBrush(style_.divider);
          FillRect(dc, &line, brush);
          DeleteObject(brush);
          y += divider_height_;
        }
        RECT row_rect = {0, y, client.right, y + row_height_};
        if (static_cast<int>(i) == hover_) {
          HBRUSH hover = CreateSolidBrush(style_.hover);
          FillRect(dc, &row_rect, hover);
          DeleteObject(hover);
        }
        SetTextColor(dc, style_.text);
        RECT text_rect = row_rect;
        text_rect.left += padding_ + icon_width_;
        text_rect.right -= padding_;
        DrawTextW(dc, row.label.c_str(), -1, &text_rect,
                  DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS |
                      (style_.rtl ? (DT_RIGHT | DT_RTLREADING) : DT_LEFT));
        if (!row.glyph.empty()) {
          HGDIOBJ previous = SelectObject(dc, glyph_font_);
          RECT glyph_rect = row_rect;
          if (style_.rtl) {
            glyph_rect.left = client.right - padding_ - icon_width_;
            glyph_rect.right = client.right - padding_;
          } else {
            glyph_rect.left = padding_;
            glyph_rect.right = padding_ + icon_width_;
          }
          DrawTextW(dc, row.glyph.c_str(), -1, &glyph_rect,
                    DT_SINGLELINE | DT_VCENTER | DT_CENTER);
          SelectObject(dc, previous);
        }
        y += row_height_;
      }
      EndPaint(hwnd, &ps);
      return 0;
    }

    case WM_MOUSEMOVE: {
      int y = padding_;
      int found = -1;
      for (size_t i = 0; i < rows_.size(); i++) {
        if (rows_[i].divider_before) y += divider_height_;
        if (GET_Y_LPARAM(lparam) >= y &&
            GET_Y_LPARAM(lparam) < y + row_height_) {
          found = static_cast<int>(i);
          break;
        }
        y += row_height_;
      }
      if (found != hover_) {
        hover_ = found;
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }

    case WM_LBUTTONUP: {
      POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      RECT client = {};
      GetClientRect(hwnd, &client);
      if (!PtInRect(&client, point)) {
        Hide();
        return 0;
      }
      int y = padding_;
      int chosen = -1;
      for (size_t i = 0; i < rows_.size(); i++) {
        if (rows_[i].divider_before) y += divider_height_;
        if (point.y >= y && point.y < y + row_height_) {
          chosen = static_cast<int>(i);
          break;
        }
        y += row_height_;
      }
      if (chosen >= 0) {
        const int id = rows_[chosen].id;
        // The callback runs after the window is gone: an action that hides the
        // app must not run while a window of ours is still up.
        Selected callback = on_selected_;
        Hide();
        if (callback) callback(id);
      }
      return 0;
    }

    case WM_LBUTTONDOWN: {
      // A click outside the client area arrives here because of the capture.
      POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      RECT client = {};
      GetClientRect(hwnd, &client);
      if (!PtInRect(&client, point)) {
        Hide();
        return 0;
      }
      return 0;
    }

    case WM_RBUTTONDOWN:
    case WM_CAPTURECHANGED:
      Hide();
      return 0;

    case WM_TIMER:
      if (wparam == kCloseTimer) {
        // A menu whose owner has gone, or that nobody is looking at, is a stray
        // window. Nothing is expected to hit this; it is the net under the
        // hooks.
        if (!IsWindowVisible(hwnd)) Hide();
      }
      return 0;

    case WM_DESTROY:
      if (window_ == hwnd) window_ = nullptr;
      return 0;
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}
