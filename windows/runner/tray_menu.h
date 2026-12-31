#ifndef RUNNER_TRAY_MENU_H_
#define RUNNER_TRAY_MENU_H_

#include <windows.h>

#include <functional>
#include <string>
#include <vector>

// One row of the tray menu, as the app hands it over.
struct GxTrayMenuRow {
  int id = 0;
  std::wstring label;
  // One character from Segoe MDL2 Assets, or empty for no icon.
  std::wstring glyph;
  // A hairline above this row: the divider that keeps Quit away from the
  // transport lines.
  bool divider_before = false;
};

// The app's own look, so the menu is the app's menu and not Windows' grey one.
struct GxTrayMenuStyle {
  COLORREF background = RGB(0x19, 0x10, 0x22);
  COLORREF text = RGB(0xF2, 0xEC, 0xFA);
  COLORREF hover = RGB(0x3A, 0x2C, 0x5A);
  COLORREF divider = RGB(0x3A, 0x2C, 0x4D);
  // The quiet tone the version line is drawn in: the app's own quiet text, so a
  // footer does not read as one more action to click.
  COLORREF quiet = RGB(0xA8, 0x9C, 0xC4);
  bool rtl = false;
  int text_scale_percent = 100;
};

// The tray icon's menu, drawn by us.
//
// Why a window and not a Win32 menu: a system menu cannot be styled at all -
// no colours, no font, no rounded corners, no right-to-left layout - and an
// owner-drawn menu still wears the system's popup frame. This is a small
// borderless window of our own, positioned at the icon, rounded by a window
// region, drawn with the app's colours and font, closed by the same gestures a
// menu is closed by.
//
// It never takes the foreground: WS_EX_NOACTIVATE and WM_MOUSEACTIVATE answer
// MA_NOACTIVATE, so opening it cannot steal typing from another window. That
// also means it never receives a key, which is why Escape is caught with a
// low-level keyboard hook while it is open, and a click anywhere outside is
// caught with the mouse capture.
class TrayMenu {
 public:
  using Selected = std::function<void(int id)>;

  // Shows the menu next to the cursor - which is where the tray icon is, since
  // this is called from the icon's own click - inside the monitor's work area.
  // Any failure to create or show it destroys it again rather than leaving a
  // window behind, and returns false so the caller can fall back.
  static bool Show(HWND owner,
                   std::vector<GxTrayMenuRow> rows,
                   GxTrayMenuStyle style,
                   Selected on_selected);

  // Closes it if it is open. Safe to call at any time.
  static void Hide();

  // True while the menu is on screen.
  static bool visible();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  static LRESULT CALLBACK KeyboardProc(int code, WPARAM wparam, LPARAM lparam);

  static HWND window_;
  static std::vector<GxTrayMenuRow> rows_;
  static GxTrayMenuStyle style_;
  static Selected on_selected_;
  static HHOOK keyboard_hook_;
  static int hover_;
  static int row_height_;
  static int divider_height_;
  static int padding_;
  static int icon_width_;
  // The space between a row's glyph and its label, the same in both reading
  // directions.
  static int gap_;
  static int footer_height_;
  static std::wstring footer_;
  static HFONT text_font_;
  static HFONT glyph_font_;
  static HFONT footer_font_;
};

#endif  // RUNNER_TRAY_MENU_H_
