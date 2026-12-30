import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Where the quick add menu opens, in the language he uses.
///
/// The menu belongs to its button: it hangs under it, its edge lines up with
/// the button's, and it stays inside the window. The first Arabic run had it
/// hard against the far edge of the window, 600px from the plus that opened
/// it, because the anchor was placed in a space that did not mirror.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('in Arabic the quick add menu hangs under its own button', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(1000, 800);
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

    final button = find.byKey(const ValueKey('quick-add-button'));
    expect(button, findsOneWidget);
    final buttonRect = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final files = find.byKey(const ValueKey('quick-add-files'));
    expect(files, findsOneWidget, reason: 'the menu did not open');
    final menuRect = tester.getRect(files);
    // The menu's panel is the item's parent; measure against the item's own
    // rect, which is inside the panel's padding.
    final gap = (menuRect.left - buttonRect.left).abs();
    expect(gap, lessThan(160),
        reason: 'the menu opened $gap px away from the button that opened it: '
            'button $buttonRect, first row $menuRect');
    expect(menuRect.left, greaterThanOrEqualTo(0));
    expect(menuRect.right, lessThanOrEqualTo(1000));
  });
}
