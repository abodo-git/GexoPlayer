import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The queue row's own actions button: does it measure 44?
///
/// The row declares a 44 floor so a thumb can hit it, and gxCompact exists so a
/// button's target is 44 rather than the 40 VisualDensity.compact gives. The
/// actions button uses gxCompact and still measured 44x40, because the dense
/// ListTile it sits in gives its trailing less height than the tile. Four pixels
/// is the difference between the app's declared target and a number that only
/// looks right.
///
/// What was wrong, and where: the button already carried gxCompact, and a tight
/// BoxConstraints.tightFor(44, 44) on it still measured 44x40 - so the button was
/// not the thing limiting it. The dense ListTile around it bounds its trailing to
/// the tile's density-adjusted minimum height, which for VisualDensity.compact is
/// 40, whatever height the tile actually takes. Giving the tile gxCompact moves
/// that bound to 44, and the row's own height does not change: 44 at the default
/// text size, 55 at 2x.
///
/// The plant is the pre-fix state: the ListTile's density back to
/// VisualDensity.compact. All three cases fail with "the actions button is
/// 40.0x40.0, under the 44 the app declares", and the row height stays 44 and 55
/// - the pitch was never what was wrong.
///
/// Thresholds, named first, in every case:
///   - the row is still 44 tall - the pitch the queue's reveal math is written
///     against, asserted by queue_reveal_test;
///   - the actions button measures at least 44 by 44 as it is drawn;
///   - the row does not overflow.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(1200, 800), 1.0, GxLang.en),
    (const Size(1200, 800), 2.0, GxLang.en),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the queue row actions button measures 44 at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
        '${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      // By key: at 2x text the row draws the title alone, so its name is not
      // an identity (see queueNarrowWidth / queueBigText in player_page).
      final row = find.byKey(
        const ValueKey('queue-row-/demo/blue_hour.mp3'),
      );
      final rowRect = tester.getRect(row);
      final button = find
          .descendant(
            of: row,
            matching: find.byWidgetPredicate((w) => w is GxIconButton),
          )
          .first;
      final buttonRect = tester.getRect(button);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('row target ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: row ${rowRect.height.toStringAsFixed(1)} '
          'tall, button ${buttonRect.width.toStringAsFixed(1)}x'
          '${buttonRect.height.toStringAsFixed(1)}, '
          'overflow ${overflow ?? "none"}');

      // 44 is the pitch at the default text size; at 2x the row is taller
      // because the text is, and the reveal reads the rendered pitch rather
      // than a constant (text_scale_test asserts the two agree).
      if (c.$2 == 1.0) {
        expect(rowRect.height, closeTo(44, 0.5),
            reason: 'the row is ${rowRect.height} tall, not the 44 pitch the '
                'reveal math uses');
      } else {
        expect(rowRect.height, greaterThanOrEqualTo(44),
            reason: 'the row is ${rowRect.height} tall, under its own floor');
      }
      expect(buttonRect.width, greaterThanOrEqualTo(43.5),
          reason: 'the actions button is ${buttonRect.width} wide');
      expect(buttonRect.height, greaterThanOrEqualTo(43.5),
          reason: 'the actions button is ${buttonRect.height} tall, under the '
              '44 the app declares');
      expect(overflow, isNull, reason: 'the row overflowed');
    });
  }

  testWidgets('a row keeps the title whole and drops the artist only when it '
      'must', (tester) async {
    // The row draws "artist · title" while that fits. At 420 - an ordinary
    // phone - the name box is 191 wide: "Gexo Quartet · Blue Hour" needs 188
    // and fits, "Neon Harbor · Night Drive" needs 240 and was cut to
    // "Neon Harbor · Night Dri...", the artist whole and the title cut. A
    // whole title is worth more than an artist beside a cut one, so the row
    // now asks the same question the strip asks and the title is the form
    // that must always be there.
    tester.view.physicalSize = const Size(420, 820);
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
    await tester.pumpAndSettle();

    // Fits: the artist stays, because it is what tells two recordings of the
    // same song apart.
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
    // Does not fit: the title alone, whole, and no cut joined name beside it.
    expect(find.text('Night Drive'), findsOneWidget);
    expect(
      find.text('Neon Harbor \u00b7 Night Drive'),
      findsNothing,
      reason: 'the joined name is too wide for this row; the title is what '
          'must survive it',
    );
  });
}
