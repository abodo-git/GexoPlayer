import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Where the three-dot menu opens.
///
/// The same rule as the quick add menu, in the other menu: a menu belongs to
/// the button that opened it, hangs under it, and lines up with its near edge,
/// in Arabic and in English. The Arabic Windows run had this one hard against
/// the right edge of a 984-wide window with its rows running off the edge, 640
/// px from the button, because a window-wide minimum had been copied onto it
/// from the playlists menu. A picture of a clipped menu is what caught it.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        frame: FakeFramePort(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> checkAnchor(WidgetTester tester, Size size, String what) async {
    await pump(tester, size);
    final button = find.byKey(const ValueKey('more-menu-button'));
    expect(button, findsOneWidget, reason: '$what: no three-dot button');
    final buttonRect = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('more-menu-settings'));
    expect(row, findsOneWidget, reason: '$what: the menu did not open');
    final rowRect = tester.getRect(row);

    // The panel's padding is small; anything within a button's width of the
    // button's near edge is a menu hanging under its own button.
    final gap = (rowRect.left - buttonRect.left).abs();
    expect(gap, lessThan(160),
        reason: '$what: the menu opened $gap px from the button that opened '
            'it - button $buttonRect, first row $rowRect');
    expect(rowRect.top, greaterThanOrEqualTo(buttonRect.bottom - 1),
        reason: '$what: the menu opened above the button, not under it');
    expect(rowRect.left, greaterThanOrEqualTo(-0.5),
        reason: '$what: the menu starts off the left edge');
    expect(rowRect.right, lessThanOrEqualTo(size.width + 0.5),
        reason: '$what: the menu ends off the right edge');
  }

  testWidgets('Arabic: the menu hangs under the three dots', (tester) async {
    GxL10n.lang = GxLang.ar;
    await checkAnchor(tester, const Size(1000, 800), 'Arabic, 1000 wide');
  });

  testWidgets('English: the menu hangs under the three dots', (tester) async {
    await checkAnchor(tester, const Size(1000, 800), 'English, 1000 wide');
  });

  testWidgets('Arabic, the narrow window: the menu still fits inside',
      (tester) async {
    GxL10n.lang = GxLang.ar;
    await checkAnchor(tester, const Size(700, 700), 'Arabic, 700 wide');
  });

  // The fault the picture showed: the panel was as wide as the window, so in
  // Arabic every row sat at the far end of it and ran off the edge. The width
  // is the thing to hold, not only the near edge.
  testWidgets('Arabic: the panel is not as wide as the window',
      (tester) async {
    GxL10n.lang = GxLang.ar;
    await pump(tester, const Size(1000, 800));
    await tester.tap(find.byKey(const ValueKey('more-menu-button')));
    await tester.pumpAndSettle();
    final rowRect =
        tester.getRect(find.byKey(const ValueKey('more-menu-settings')));
    expect(rowRect.width, lessThan(600),
        reason: 'the panel is window-wide again: the first row is '
            '${rowRect.width} px of a 1000 px window');
  });
}
