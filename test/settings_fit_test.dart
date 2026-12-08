// ignore_for_file: deprecated_member_use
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
        final sv = find.byType(SingleChildScrollView);
        expect(sv, findsOneWidget, reason: 'the sheet is not a scroll view');

        // Every control in the sheet ends inside the window, so nothing needs
        // a drag to be reached.
        var checked = 0;
        for (final t in tester.widgetList<SwitchListTile>(
          find.byType(SwitchListTile),
        )) {
          final r = tester.getRect(find.byWidget(t));
          expect(
            r.bottom,
            lessThanOrEqualTo(win.height + 0.5),
            reason: 'a switch ends ${r.bottom} in a ${win.height} window',
          );
          checked++;
        }
        expect(checked, greaterThan(0), reason: 'no switch was measured');

        // And the sheet says the same thing: there is nothing to scroll.
        final st = tester.state<ScrollableState>(
          find.descendant(of: sv, matching: find.byType(Scrollable)).first,
        );
        expect(
          st.position.maxScrollExtent,
          0,
          reason: 'the sheet scrolls by ${st.position.maxScrollExtent} px '
              'with no affordance saying so',
        );
      });
    }
  }
}
