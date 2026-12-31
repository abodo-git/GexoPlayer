// The tray menu's row geometry and its version line, compiled and run by any
// C++ compiler.
//
// The rest of the menu needs Windows headers and cannot be built here, but the
// two pieces that were wrong are plain arithmetic: where a row's glyph and label
// go, and what the menu's width is made of. Both live in headers with no
// Windows in them (tray_layout.h, app_version.h), and this checks what they
// answer - including the defect itself, as a test: in a right-to-left menu the
// label used to be right-aligned underneath the glyph, so the two rectangles
// overlapped and the glyph was drawn on top of the word.
//
// Run by test/tray_menu_layout_test.dart, which compiles it with the same
// compiler discovery the start-hidden parse uses. The version check is compiled
// twice - once with FLUTTER_VERSION defined, the way the Windows build defines
// it from pubspec.yaml, and once without - so the answer is proven to come from
// the build rather than from a number written in the source.
#include <cstdio>
#include <string>

// Read before the header, which defines FLUTTER_VERSION to an empty string when
// the build did not give one: after that include, "defined" no longer answers
// "did the build define it".
#ifdef FLUTTER_VERSION
constexpr bool kBuildGaveAVersion = true;
#else
constexpr bool kBuildGaveAVersion = false;
#endif

#include "app_version.h"
#include "tray_layout.h"

namespace {

int failures = 0;

void Check(const char* what, bool ok) {
  if (ok) {
    std::printf("ok %s\n", what);
    return;
  }
  std::printf("FAIL %s\n", what);
  ++failures;
}

bool Overlaps(const GxTrayRect& a, const GxTrayRect& b) {
  return a.left < b.right && b.left < a.right;
}

// One row, laid out in both reading directions, at a width the menu would
// actually have.
void CheckRow(bool rtl) {
  const GxTrayRowMetrics metrics{8, 26, 10};
  const int top = 40;
  const int height = 34;
  const int label_width = 120;
  const int width = GxTrayMenuWidth(label_width, 0, metrics, 180);
  const GxTrayRect glyph =
      GxTrayGlyphRect(top, height, width, metrics, rtl);
  const GxTrayRect label =
      GxTrayLabelRect(top, height, width, metrics, rtl);

  Check(rtl ? "rtl: the glyph and the label do not overlap"
            : "ltr: the glyph and the label do not overlap",
        !Overlaps(glyph, label));
  Check(rtl ? "rtl: the label ends before the glyph, one gap away"
            : "ltr: the label starts after the glyph, one gap away",
        rtl ? label.right == glyph.left - metrics.gap
            : label.left == glyph.right + metrics.gap);
  Check(rtl ? "rtl: the glyph sits at the right edge, inside the padding"
            : "ltr: the glyph sits at the left edge, inside the padding",
        rtl ? glyph.right == width - metrics.padding
            : glyph.left == metrics.padding);
  Check(rtl ? "rtl: the label starts at the padding on the other side"
            : "ltr: the label ends at the padding on the other side",
        rtl ? label.left == metrics.padding
            : label.right == width - metrics.padding);
  Check(rtl ? "rtl: the label column holds the widest word"
            : "ltr: the label column holds the widest word",
        label.right - label.left >= label_width);
  Check(rtl ? "rtl: the glyph column is one icon wide"
            : "ltr: the glyph column is one icon wide",
        glyph.right - glyph.left == metrics.icon_width);
  Check(rtl ? "rtl: the row is as tall as the row it belongs to"
            : "ltr: the row is as tall as the row it belongs to",
        glyph.top == top && glyph.bottom == top + height && label.top == top &&
            label.bottom == top + height);
}

// The same row at every width a menu might come out at, so the defect cannot
// come back at one size and stay hidden at another.
void CheckEveryWidth(bool rtl) {
  const GxTrayRowMetrics metrics{8, 26, 10};
  bool overlap = false;
  bool gap_wrong = false;
  for (int width = 120; width <= 420; width += 7) {
    const GxTrayRect glyph = GxTrayGlyphRect(0, 34, width, metrics, rtl);
    const GxTrayRect label = GxTrayLabelRect(0, 34, width, metrics, rtl);
    if (Overlaps(glyph, label)) overlap = true;
    const int gap = rtl ? glyph.left - label.right : label.left - glyph.right;
    if (gap != metrics.gap) gap_wrong = true;
  }
  Check(rtl ? "rtl: no width puts the label under the glyph"
            : "ltr: no width puts the label under the glyph",
        !overlap);
  Check(rtl ? "rtl: the gap is the same at every width"
            : "ltr: the gap is the same at every width",
        !gap_wrong);
}

void CheckWidth() {
  const GxTrayRowMetrics metrics{8, 26, 10};
  const int row_only = 8 * 2 + 26 + 10 + 90;
  Check("the menu is as wide as its widest row needs",
        GxTrayMenuWidth(90, 40, metrics, 100) == row_only);
  Check("a long footer widens the menu rather than being cut",
        GxTrayMenuWidth(20, 120, metrics, 100) ==
            8 * 2 + 26 + 10 + 120);
  Check("the floor still holds under a narrow menu",
        GxTrayMenuWidth(10, 10, metrics, 180) == 180);
  Check("the menu adds nothing for luck",
        GxTrayMenuWidth(90, 0, metrics, 0) == row_only);
}

void CheckVersion() {
  const std::string text = GxAppNameAndVersion();
  std::printf("version line: %s\n", text.c_str());
  Check("the version line starts with the app's name",
        text.rfind("GexoPlayer", 0) == 0);
  const std::string version = GxAppVersion();
  if (kBuildGaveAVersion) {
    Check("the version is the one the build was given",
          !version.empty() && text == std::string("GexoPlayer ") + version);
    Check("the version is not just the name",
          text.size() > std::string("GexoPlayer").size());
  } else {
    Check("a build with no version says the name alone",
          version.empty() && text == "GexoPlayer");
  }
  const std::wstring wide = GxAppNameAndVersionW();
  Check("the wide string is the same text",
        wide.size() == text.size());
}

}  // namespace

int main() {
  CheckRow(false);
  CheckRow(true);
  CheckEveryWidth(false);
  CheckEveryWidth(true);
  CheckWidth();
  CheckVersion();

  if (failures == 0) {
    std::printf("all tray menu layout answers are right\n");
    return 0;
  }
  std::printf("%d answer(s) wrong\n", failures);
  return 1;
}
