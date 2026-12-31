#include "tray_menu.h"

#include <windowsx.h>

#include <algorithm>

#include "app_version.h"
#include "tray_layout.h"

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
int TrayMenu::gap_ = 10;
int TrayMenu::footer_height_ = 24;
std::wstring TrayMenu::footer_;
HFONT TrayMenu::text_font_ = nullptr;
HFONT TrayMenu::glyph_font_ = nullptr;
HFONT TrayMenu::footer_font_ = nullptr;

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
  gap_ = Scale(10, style_.text_scale_percent);
  footer_height_ = Scale(24, style_.text_scale_percent);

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
  if (footer_font_) DeleteObject(footer_font_);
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
  // The version line is a footnote, not a row: two points under the labels it
  // sits beneath, so it is legible and still not mistaken for something to
  // click.
  int footer_height_px = -MulDiv(Scale(11, style_.text_scale_percent), dpi, 72);
  footer_font_ = CreateFontW(footer_height_px, 0, 0, 0, FW_NORMAL, FALSE, FALSE,
                             FALSE, DEFAULT_CHARSET, OUT_TT_PRECIS,
                             CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                             DEFAULT_PITCH | FF_DONTCARE, L"Segoe UI");

  // The app's name and the version this build was made from. The string is the
  // runner's own (app_version.h reads FLUTTER_VERSION, which the build fills
  // from pubspec.yaml), so the menu cannot drift from the version it is part of.
  footer_ = GxAppNameAndVersionW();
  const GxTrayRowMetrics metrics = {padding_, icon_width_, gap_};

  // The widest row and the footer decide the width, each measured with the font
  // it will be drawn in and by DrawText itself rather than guessed from a
  // character count: the measurement and the drawing are then one layout
  // engine, so a label cannot come out wider than the menu measured for it.
  int label_width = 0;
  int footer_width = 0;
  HDC dc = GetDC(nullptr);
  if (dc) {
    HGDIOBJ previous = SelectObject(dc, text_font_);
    for (const auto& row : rows_) {
      RECT extent = {0, 0, 0, 0};
      DrawTextW(dc, row.label.c_str(), -1, &extent,
                DT_SINGLELINE | DT_CALCRECT);
      // The two scaled pixels are the drawing pass's own rounding, not slack: a
      // label measured at its exact extent and then drawn with DT_END_ELLIPSIS
      // can lose its last letter to a difference between the two passes.
      label_width = std::max<int>(
          label_width,
          extent.right - extent.left + Scale(2, style_.text_scale_percent));
    }
    if (!footer_.empty()) {
      SelectObject(dc, footer_font_);
      RECT extent = {0, 0, 0, 0};
      DrawTextW(dc, footer_.c_str(), -1, &extent, DT_SINGLELINE | DT_CALCRECT);
      footer_width = extent.right - extent.left +
                     Scale(2, style_.text_scale_percent);
    }
    SelectObject(dc, previous);
    ReleaseDC(nullptr, dc);
  }
  int height = padding_ * 2;
  for (const auto& row : rows_) {
    height += row_height_;
    if (row.divider_before) height += divider_height_;
  }
  if (!footer_.empty()) height += divider_height_ + footer_height_;
  int width = GxTrayMenuWidth(label_width, footer_width, metrics,
                              Scale(180, style_.text_scale_percent));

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
  if (footer_font_) {
    DeleteObject(footer_font_);
    footer_font_ = nullptr;
  }
  footer_.clear();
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

      // Two rectangles per row, from one place (tray_layout.h): the glyph at the
      // edge the eye starts from, the label after it and past the gap. The row
      // used to inset its label as if the glyph column were not there, so in
      // Arabic the word was right-aligned underneath its own glyph and the
      // glyph was drawn on top of it in the same colour.
      const GxTrayRowMetrics metrics = {padding_, icon_width_, gap_};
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
        const GxTrayRect label =
            GxTrayLabelRect(y, row_height_, client.right, metrics, style_.rtl);
        RECT text_rect = {label.left, label.top, label.right, label.bottom};
        SetTextColor(dc, style_.text);
        DrawTextW(dc, row.label.c_str(), -1, &text_rect,
                  DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS |
                      (style_.rtl ? (DT_RIGHT | DT_RTLREADING) : DT_LEFT));
        if (!row.glyph.empty()) {
          HGDIOBJ previous = SelectObject(dc, glyph_font_);
          const GxTrayRect glyph =
              GxTrayGlyphRect(y, row_height_, client.right, metrics, style_.rtl);
          RECT glyph_rect = {glyph.left, glyph.top, glyph.right, glyph.bottom};
          DrawTextW(dc, row.glyph.c_str(), -1, &glyph_rect,
                    DT_SINGLELINE | DT_VCENTER | DT_CENTER);
          SelectObject(dc, previous);
        }
        y += row_height_;
      }
      // The app's name and the version it was built from, quiet under a
      // hairline: the one line in this menu that is not an action. It is drawn
      // in the labels' column, not the glyphs', so it reads as a footnote to
      // them rather than as another row.
      if (!footer_.empty()) {
        RECT line = {padding_, y + divider_height_ / 2,
                     client.right - padding_, y + divider_height_ / 2 + 1};
        HBRUSH brush = CreateSolidBrush(style_.divider);
        FillRect(dc, &line, brush);
        DeleteObject(brush);
        y += divider_height_;
        const GxTrayRect footer =
            GxTrayLabelRect(y, footer_height_, client.right, metrics, style_.rtl);
        RECT footer_rect = {footer.left, footer.top, footer.right, footer.bottom};
        HGDIOBJ previous = SelectObject(dc, footer_font_);
        SetTextColor(dc, style_.quiet);
        // No DT_RTLREADING here: this line is a name and a number, both written
        // left to right, and it is placed by the alignment flag alone.
        DrawTextW(dc, footer_.c_str(), -1, &footer_rect,
                  DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS |
                      (style_.rtl ? DT_RIGHT : DT_LEFT));
        SelectObject(dc, previous);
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
      if (chosen < 0) {
        // A click on the version line, or on the padding around the rows, is a
        // click on the menu and nothing else: it closes the menu, the way a
        // click on a menu's own edge does. Leaving it open would read as a
        // control that does not answer.
        Hide();
        return 0;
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
