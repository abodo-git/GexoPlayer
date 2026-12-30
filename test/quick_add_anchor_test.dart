import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Where the quick add menu opens.
///
/// A menu belongs to the button that opened it: it hangs under it and its near
/// edge lines up with the button's, in Arabic and in English. The Arabic
/// Windows run had it hard against the right edge of the header, 634px from the
/// plus, because a window-wide minimum had been copied onto it from the
/// playlists menu - so the panel was as wide as the window and its two rows sat
/// at the far end of it. On screen that reads as a menu belonging to nothing.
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
        // The window's own four controls are part of the row this measures.
        frame: FakeFramePort(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> checkAnchor(WidgetTester tester, Size size, String what) async {
    await pump(tester, size);
    final button = find.byKey(const ValueKey('quick-add-button'));
    expect(button, findsOneWidget, reason: '$what: no quick add button');
    final buttonRect = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('quick-add-files'));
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

  testWidgets('Arabic: the menu hangs under the plus', (tester) async {
    GxL10n.lang = GxLang.ar;
    await checkAnchor(tester, const Size(1000, 800), 'Arabic, 1000 wide');
  });

  testWidgets('English: the menu hangs under the plus', (tester) async {
    await checkAnchor(tester, const Size(1000, 800), 'English, 1000 wide');
  });

  testWidgets('Arabic, the narrow window: the menu still fits inside',
      (tester) async {
    GxL10n.lang = GxLang.ar;
    await checkAnchor(tester, const Size(700, 700), 'Arabic, 700 wide');
  });
}
