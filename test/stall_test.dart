import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A file that opens and then stops moving.
///
/// This is the failure a person meets as "it just stopped", and the load-failure
/// path does not cover it: nothing failed, nothing errored, the file opened and
/// then the position stopped arriving while the engine still said it was
/// playing.
///
/// The threshold, named first: two seconds without a position event while the
/// engine says it is playing is a stall, because mpv emits several position
/// events a second and two seconds of silence is not a slow tick. While stalled
/// the transport must stop claiming playback - it shows a spinner and its
/// tooltip says Stalled - and it must go back to the pause glyph, without a
/// notice to dismiss, as soon as the position moves again.
///
/// The plant is the first case: a player that keeps emitting position must
/// never show the spinner, however long it runs. If that ever passes with a
/// spinner, the detection is not measuring the position at all.
GxTrack tk(String path, String title) => GxTrack(path, title)
  ..duration = const Duration(seconds: 200)
  ..metaLoaded = true;

Future<FakeBackend> pumpPlaying(WidgetTester tester) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final backend = FakeBackend();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PlayerPage(
      backend: backend,
      persist: false,
      initialTracks: [tk('/m/a.mp3', 'Blue Hour'), tk('/m/b.mp3', 'Amber')],
    ),
  ));
  await tester.pump();
  await tester.pumpAndSettle();
  // Playing, so the transport is showing Pause and the stall check is live: a
  // paused player is not stalled, it is paused.
  await tester.tap(find.byTooltip(tr('Play')));
  await tester.pump();
  await tester.pumpAndSettle();
  backend.emitDuration(const Duration(seconds: 200));
  backend.emitPosition(const Duration(seconds: 1));
  await tester.pump();
  return backend;
}

Finder get stalledMark => find.byKey(const ValueKey('transport-stalled'));

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('a player that keeps moving never claims to be stalled', (
    tester,
  ) async {
    // The plant.
    final b = await pumpPlaying(tester);
    for (var i = 0; i < 6; i++) {
      b.emitPosition(Duration(seconds: 10 + i));
      await tester.pump(const Duration(seconds: 1));
    }
    // ignore: avoid_print
    print('moving: stalled mark ${stalledMark.evaluate().length}');
    expect(stalledMark, findsNothing,
        reason: 'the transport claimed a stall while the position kept moving');
    expect(find.byTooltip(tr('Pause')), findsOneWidget,
        reason: 'a playing, moving player must still offer Pause');
  });

  testWidgets('a stall stops the transport claiming playback, and clears',
      (tester) async {
    final b = await pumpPlaying(tester);
    b.emitPosition(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(stalledMark, findsNothing);

    // Nothing more arrives. Two one-second checks with no position event.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    // ignore: avoid_print
    print('stalled: mark ${stalledMark.evaluate().length}, '
        'pause tooltip ${find.byTooltip(tr('Pause')).evaluate().length}');
    expect(stalledMark, findsOneWidget,
        reason: 'the position stopped for three seconds and the transport still '
            'claimed to be playing');
    expect(find.byTooltip(tr('Stalled')), findsOneWidget,
        reason: 'the control does not say what state it is in');

    // And it comes back on its own when the position moves again.
    b.emitPosition(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    // ignore: avoid_print
    print('resumed: mark ${stalledMark.evaluate().length}');
    expect(stalledMark, findsNothing,
        reason: 'the player resumed and the spinner stayed');
    expect(find.byTooltip(tr('Pause')), findsOneWidget);
  });
}
