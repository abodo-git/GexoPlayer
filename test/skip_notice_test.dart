import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// A file that is not there, and what the screen says about it.
///
/// Skipping is right - a missing file must not stop the music - but the screen
/// used to say nothing at all, so a queue that walked past a track looked
/// exactly like one that played straight through. Two places say it now, and
/// they do different jobs: the notice on the now-playing screen is the event
/// of passing the track over, and the strike on the up-next row is the state
/// of that row, which is still in the queue and still looks playable without
/// it.
void main() {
  setUpAll(loadTestFonts);

  late FakeBackend fake;
  late AudioEngine engine;
  final tick = ValueNotifier(0);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  /// Three tracks, the first of them a path that is not on disk, already
  /// playing: the state the skip is a response to.
  Future<void> open(
    WidgetTester tester, {
    Duration duration = const Duration(minutes: 2),
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    fake = FakeBackend();
    engine = AudioEngine(
      backend: fake,
      onChanged: () => tick.value++,
      checkFiles: false,
    );
    final gone = GxTrack('/demo/gone.mp3', 'Gone')
      ..artist = 'Nobody'
      ..duration = const Duration(minutes: 2);
    final tracks = demoTracks(cover: cover);
    engine.playlist.add([gone, tracks[0], tracks[1]]);
    await engine.playIndex(0);
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: tick,
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(duration),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a skipped file is named on the screen and struck through', (
    tester,
  ) async {
    await open(tester);
    expect(engine.playlist.current?.path, '/demo/gone.mp3');
    expect(
      find.byKey(const ValueKey('np-skip-notice')),
      findsNothing,
      reason: 'nothing has been skipped yet',
    );

    fake.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);
    expect(find.text('${tr('Skipped')}: '), findsOneWidget);
    final struck = find.textContaining(tr('(file missing)'));
    expect(struck, findsOneWidget, reason: 'the words the queue list uses');
    expect(
      tester.widget<Text>(struck).style?.decoration,
      TextDecoration.lineThrough,
      reason: 'and the same strike, so one idea has one representation',
    );
    expect(
      engine.playlist.current?.path,
      '/demo/blue_hour.mp3',
      reason: 'the queue still moved on: the music did not stop',
    );
    expect(engine.lastSkipped?.path, '/demo/gone.mp3');
  });

  testWidgets('the notice clears when the next track starts', (tester) async {
    await open(tester);
    fake.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);

    await engine.playIndex(2);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('np-skip-notice')),
      findsNothing,
      reason: 'a notice about the transition, not a permanent mark',
    );
  });

  testWidgets('a missing row in up next is marked and cannot be tapped', (
    tester,
  ) async {
    await open(tester);
    engine.playlist.tracks[2].missing = true;
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();

    final row = find.textContaining(tr('(file missing)'));
    expect(row, findsOneWidget, reason: 'the row says it cannot play');
    final tile = tester.widget<ListTile>(
      find.ancestor(of: row, matching: find.byType(ListTile)).first,
    );
    expect(tile.enabled, isFalse);
    expect(tile.onTap, isNull, reason: 'a dead row must not be selectable');

    final live = tester.widget<ListTile>(
      find
          .ancestor(of: find.text('Blue Hour'), matching: find.byType(ListTile))
          .first,
    );
    expect(live.enabled, isTrue, reason: 'the planted control: a row that plays');
    expect(live.onTap, isNotNull);
  });

  testWidgets('unknown length hides both labels, nothing loaded keeps 0:00', (
    tester,
  ) async {
    // A track is loaded but its length has not arrived: 0:00 / 0:00 would read
    // as a measurement of a track whose length nobody knows yet.
    await open(tester, duration: Duration.zero);
    expect(engine.playlist.current, isNotNull);
    expect(
      find.text('0:00'),
      findsNothing,
      reason: 'unknown is not zero',
    );

    // The genuine zero: nothing loaded at all.
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: AudioEngine(
            backend: FakeBackend(),
            onChanged: () {},
            checkFiles: false,
          ),
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(Duration.zero),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('0:00'),
      findsWidgets,
      reason: 'with nothing loaded the zeros are true and they stay',
    );
  });
}
