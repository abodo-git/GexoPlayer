#ifndef RUNNER_TRAY_LAYOUT_H_
#define RUNNER_TRAY_LAYOUT_H_

#include <algorithm>
#include <initializer_list>

// The geometry of one tray menu row, in pixels from the menu's top-left corner.
struct GxTrayRect {
  int left = 0;
  int top = 0;
  int right = 0;
  int bottom = 0;
};

// The measurements a row is laid out from, already scaled for the display.
struct GxTrayRowMetrics {
  int padding = 0;
  int icon_width = 0;
  int gap = 0;
};

// Where a row's glyph goes: the edge the eye starts from, which is the right in
// a right-to-left menu and the left in a left-to-right one.
//
// A function in its own header, with no Windows in it, for the reason the
// start-hidden parse is one: this is the piece that was wrong, it can be
// compiled and run anywhere, and tool/win/tray_layout_test.cpp does exactly
// that on every machine that runs the suite.
inline GxTrayRect GxTrayGlyphRect(int top, int height, int width,
                                  const GxTrayRowMetrics& metrics, bool rtl) {
  GxTrayRect rect;
  rect.top = top;
  rect.bottom = top + height;
  if (rtl) {
    rect.right = width - metrics.padding;
    rect.left = rect.right - metrics.icon_width;
  } else {
    rect.left = metrics.padding;
    rect.right = rect.left + metrics.icon_width;
  }
  return rect;
}

// Where a row's label goes: the rest of the row, beginning past the glyph and
// the gap between them, and ending at the padding on the other side.
//
// The defect this replaces: in Arabic the label's own inset was computed as if
// the glyph column were not there, so the word was right-aligned underneath its
// glyph. The glyph was then drawn on top of the word's last letters in the same
// colour - "the glyph sits above the word" where the letters were thin, and no
// glyph at all where they were thick enough to swallow it.
inline GxTrayRect GxTrayLabelRect(int top, int height, int width,
                                  const GxTrayRowMetrics& metrics, bool rtl) {
  GxTrayRect rect;
  rect.top = top;
  rect.bottom = top + height;
  if (rtl) {
    rect.left = metrics.padding;
    rect.right = width - metrics.padding - metrics.icon_width - metrics.gap;
  } else {
    rect.left = metrics.padding + metrics.icon_width + metrics.gap;
    rect.right = width - metrics.padding;
  }
  return rect;
}

// The narrowest menu that holds its widest row and its footer.
//
// The footer sits in the label's column rather than under the glyph, so it is
// measured with the same inset a label gets. Nothing is added for luck: the
// menu used to carry 24 scaled pixels nobody could account for, and a menu
// wider than its widest word is a menu that covers what is behind it.
inline int GxTrayMenuWidth(int widest_label, int footer_width,
                           const GxTrayRowMetrics& metrics, int minimum) {
  const int for_rows =
      metrics.padding * 2 + metrics.icon_width + metrics.gap + widest_label;
  const int for_footer = metrics.padding * 2 + metrics.icon_width +
                         metrics.gap + footer_width;
  return std::max({for_rows, for_footer, minimum});
}

#endif  // RUNNER_TRAY_LAYOUT_H_
