import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A menu has to sit inside the window.
///
/// Flutter's PopupMenuButton clamps itself to the screen margin, but MenuAnchor
/// does not, and in an RTL window that means a menu opened from a top-bar button
/// can hang off the left edge - measured at x=-316 with a width of 580 in a
/// 280-wide window when the playlists menu was first converted. This app's
/// primary locale is Arabic, so that is not a cosmetic miss.
///
/// Every menu that converts has to pass this at the narrowest width the app
/// supports and at a wide one, which is why it is a shared assertion rather than
/// a fix inside one menu.

/// The window a widget test is laid out in.
Rect windowRect(WidgetTester tester) {
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  return Offset.zero & size;
}

/// Fails unless [r] is inside [window], leaving [margin] on every side.
/// [margin] defaults to 0 because a menu flush against an edge is inside the
/// window, and MenuAnchor clamps to the edge and ignores the offset that would
/// pull it back in. The defect this exists for is a menu that hangs off the
/// window entirely, not one that touches its edge.
void expectRectInsideWindow(
  Rect r,
  Rect window, {
  double margin = 0,
  String what = 'the menu',
}) {
  expect(
    r.left >= window.left + margin - 0.5,
    isTrue,
    reason: '$what starts at ${r.left}, off the left edge of a '
        '${window.width}-wide window',
  );
  expect(
    r.right <= window.right - margin + 0.5,
    isTrue,
    reason: '$what ends at ${r.right}, off the right edge of a '
        '${window.width}-wide window',
  );
  expect(
    r.top >= window.top - 0.5,
    isTrue,
    reason: '$what starts at ${r.top}, above the top of the window',
  );
  expect(
    r.bottom <= window.bottom + 0.5,
    isTrue,
    reason: '$what ends at ${r.bottom}, below the bottom of the window',
  );
}

/// Fails unless every item of the open menu is inside the window.
void expectMenuInsideWindow(
  WidgetTester tester,
  Finder items, {
  double margin = 0,
}) {
  expect(
    items,
    findsWidgets,
    reason: 'no menu items are on screen, so the menu did not open',
  );
  final window = windowRect(tester);
  for (var i = 0; i < items.evaluate().length; i++) {
    expectRectInsideWindow(
      tester.getRect(items.at(i)),
      window,
      margin: margin,
      what: 'menu item $i',
    );
  }
}
