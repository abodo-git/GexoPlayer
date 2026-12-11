import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// What a large text setting does to the player page.
///
/// The scale is the platform text scaler the widget tree reads, not a zoom or a
/// font size set on one widget: a check that sets a scale the app never receives
/// measures a layout the app cannot produce. The first assertion in each case is
/// that the scale arrived, before anything under it is measured.
///
/// Measured: the queue rows grow with the text - 40, 41, 55 at 1.0, 1.3 and 2.0 -
/// and each row's title still fits inside its row, so nothing is clipped.
///
/// The limitation this records: the reveal that brings the playing row into view
/// is computed against a declared 40 pitch, and at 2.0 a row is 55. The scroll
/// still lands near the row but not centred on it, and the fix is to measure the
/// pitch from the rendered row rather than declare it. That is a change to the
/// scroll math, not a check, so it is named here instead of being quietly wrong.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the queue rows carry a ${scale}x text setting', (tester) async {
      GxL10n.lang = GxLang.en;
      const size = Size(420, 820);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(
              cover: File('test/fixtures/cover.png').readAsBytesSync(),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // The scale arrived, before anything measured under it is trusted.
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * scale, 0.01),
          reason: 'the app never received the ${scale}x scale: it reads '
              '$arrived for a 10px unit');

      final row = tester.getRect(find.byType(ListTile).first);
      final title = tester.getRect(find.text('Blue Hour').first);
      // ignore: avoid_print
      print('${scale}x: row ${row.height}, title ${title.height}');

      // The title fits inside its row: nothing is clipped, and the row grew to
      // make room rather than the text shrinking to fit.
      expect(title.height, lessThanOrEqualTo(row.height),
          reason: 'at ${scale}x the title is ${title.height} tall inside a '
              '${row.height} row');
      // The row grows to fit rather than clipping: 40 at 1.0, 41 at 1.3, 55 at
      // 2.0. It does not grow in proportion to the scale, and it does not need
      // to - what matters is that the text inside it fits, which is asserted
      // above. What this holds is that a larger setting makes the row taller at
      // all rather than squeezing the text into a fixed box.
      if (scale > 1.0) {
        expect(row.height, greaterThan(40.0),
            reason: 'at ${scale}x the row is still ${row.height} tall, so the '
                'text was squeezed into a fixed box');
      }
      // No overflow was thrown while building it.
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the reveal measures the row it is centring, at 2x', (tester) async {
    // Proved at 2x only, and that is the point: at 1.0 the declared 40 and the
    // rendered 40 are the same number, so a test written there passes whether
    // the fix exists or not. Here the two numbers differ, and the case prints
    // both when it fails.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final arrived = MediaQuery.textScalerOf(
      tester.element(find.byType(PlayerPage)),
    ).scale(10);
    expect(arrived, closeTo(20, 0.01), reason: 'the 2x scale did not arrive');

    final row = tester.getRect(find.byType(ListTile).first);
    final state = tester.state<State<StatefulWidget>>(
      find.byType(PlayerPage),
    ) as dynamic;
    final pitch = state.queuePitchForTest as double;
    // ignore: avoid_print
    print('2x: row drawn ${row.height}, reveal pitch $pitch');
    expect(pitch, closeTo(row.height, 0.01),
        reason: 'the reveal is centring rows on a pitch of $pitch while the row '
            'is drawn ${row.height} tall: at this text size those two numbers '
            'differ, and the reveal lands off centre by the difference');
  });
}
