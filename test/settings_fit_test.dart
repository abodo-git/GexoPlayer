import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The settings sheet has to fit the window it is opened in, or say that it
/// scrolls. Measured, because a frame of the sheet at the bottom edge of a
/// window reads like content cut off when it is only the window's own edge -
/// that is how this check came to exist.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));

  for (final size in [const Size(420, 820), const Size(420, 700)]) {
    for (final ar in [true, false]) {
      testWidgets('settings fits ${size.width.toInt()}x${size.height.toInt()} '
          '${ar ? "ar" : "en"}', (tester) async {
        GxL10n.lang = ar ? GxLang.ar : GxLang.en;
        addTearDown(() => GxL10n.lang = GxLang.en);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: PlayerPage(
              backend: FakeBackend(),
              persist: false,
              initialTracks: demoTracks(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr('Settings')));
        await tester.pumpAndSettle();

        final win = tester.view.physicalSize / tester.view.devicePixelRatio;

        // The sheet is inside the window, and it leaves the top of the window
        // as the scrim a person taps to close it.
        final sheetRect = tester.getRect(find.byType(BottomSheet));
        expect(sheetRect.top, greaterThanOrEqualTo(win.height * 0.05),
            reason: 'the sheet leaves no scrim to tap: it starts at '
                '${sheetRect.top} in a ${win.height} window');
        expect(sheetRect.bottom, lessThanOrEqualTo(win.height + 0.5));

        final sv = find.byType(SingleChildScrollView);
        expect(sv, findsOneWidget, reason: 'the sheet is not a scroll view');

        // The panel carries every setting, and on a small window it is longer
        // than the sheet. The promise is that nothing is cut off: the first
        // row is in view when it opens, and the last one is in view after a
        // drag, with the whole row inside the window.
        final first = find.byType(SwitchListTile).first;
        final firstRect = tester.getRect(first);
        expect(firstRect.top, greaterThanOrEqualTo(0),
            reason: 'the first switch starts above the window');
        expect(firstRect.bottom, lessThanOrEqualTo(win.height + 0.5),
            reason: 'the first switch is below the window edge');

        final last = find.byKey(const ValueKey('reset-settings'));
        expect(last, findsOneWidget, reason: 'the reset row is not in the sheet');
        await tester.drag(sv, const Offset(0, -4000));
        await tester.pumpAndSettle();
        final lastRect = tester.getRect(last);
        expect(lastRect.bottom, lessThanOrEqualTo(win.height + 0.5),
            reason: 'the last row ends at ${lastRect.bottom} in a '
                '${win.height} window, so it cannot be reached');
        expect(lastRect.top, greaterThanOrEqualTo(0),
            reason: 'the last row starts above the window');
      });
    }
  }
}
