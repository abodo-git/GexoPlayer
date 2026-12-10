import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/media_keys.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  const cued = MediaKeyState(hasTrack: true);
  const playing = MediaKeyState(hasTrack: true, playing: true);
  const finished = MediaKeyState(hasTrack: true, completed: true);
  const queue = MediaKeyState(
    hasTrack: true,
    playing: true,
    canNext: true,
    canPrevious: true,
  );

  group('what a key means', () {
    test('nothing cued: every key is ignored', () {
      for (final k in MediaKey.values) {
        expect(
          resolveMediaKey(k, const MediaKeyState()).intent,
          MediaKeyIntent.ignore,
          reason: '$k must do nothing when nothing is cued',
        );
      }
    });

    test('play pauses nothing and never restarts a running track', () {
      expect(resolveMediaKey(MediaKey.play, playing).intent, MediaKeyIntent.ignore);
      expect(resolveMediaKey(MediaKey.play, cued).intent, MediaKeyIntent.play);
    });

    test('a finished queue is restarted, not resumed at its end', () {
      expect(resolveMediaKey(MediaKey.play, finished).intent, MediaKeyIntent.restart);
      expect(
        resolveMediaKey(MediaKey.playPause, finished).intent,
        MediaKeyIntent.restart,
        reason: 'the play/pause key on a finished queue means play it again',
      );
    });

    test('pause on a paused player is not a play', () {
      expect(resolveMediaKey(MediaKey.pause, cued).intent, MediaKeyIntent.ignore);
      expect(resolveMediaKey(MediaKey.pause, playing).intent, MediaKeyIntent.pause);
      expect(resolveMediaKey(MediaKey.playPause, cued).intent, MediaKeyIntent.toggle);
    });

    test('stop is allowed while paused: it means let go of the track', () {
      expect(resolveMediaKey(MediaKey.stop, cued).intent, MediaKeyIntent.stop);
      expect(resolveMediaKey(MediaKey.stop, playing).intent, MediaKeyIntent.stop);
    });

    test('skip keys follow what the queue can do', () {
      expect(resolveMediaKey(MediaKey.next, cued).intent, MediaKeyIntent.ignore);
      expect(resolveMediaKey(MediaKey.previous, cued).intent, MediaKeyIntent.ignore);
      expect(resolveMediaKey(MediaKey.next, queue).intent, MediaKeyIntent.next);
      expect(resolveMediaKey(MediaKey.previous, queue).intent, MediaKeyIntent.previous);
    });

    test('volume keys carry the same step the arrow keys use', () {
      expect(
        resolveMediaKey(MediaKey.volumeUp, playing).volumeBy,
        mediaKeyVolumeStep,
      );
      expect(
        resolveMediaKey(MediaKey.volumeDown, playing).volumeBy,
        -mediaKeyVolumeStep,
      );
    });
  });

  testWidgets('the page sends its media keys through the rules layer', (
    tester,
  ) async {
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: fake,
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.isPlaying, isFalse, reason: 'the control: cued, not playing');

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pumpAndSettle();
    expect(fake.isPlaying, isTrue, reason: 'the control: the key started it');

    await tester.sendKeyEvent(LogicalKeyboardKey.mediaStop);
    await tester.pumpAndSettle();

    // The old page handler only paused on this key; the rules layer stops,
    // which clears the position.
    expect(fake.lastSeek, Duration.zero);
    expect(fake.isPlaying, isFalse);
  });

  group('the router drives the engine', () {
    late FakeBackend fake;
    late AudioEngine engine;
    late GxMediaKeyRouter router;

    setUp(() {
      fake = FakeBackend();
      engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
      router = GxMediaKeyRouter(engine);
    });

    test('play/pause on a finished queue seeks to zero and plays', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.finishTrack();
      await Future<void>.delayed(Duration.zero);
      expect(engine.ended, isTrue, reason: 'the one track ran out');

      await router.handle(MediaKey.playPause);

      expect(fake.lastSeek, Duration.zero);
      expect(engine.playing, isTrue);
      expect(engine.ended, isFalse);
    });

    test('the seek is what makes it a restart, not the toggle', () async {
      // Planted control: the old behaviour was a bare toggle. It clears
      // `ended` too, so a check that only looked at `ended` would pass on a
      // player that resumed at the end of a finished track and ended again on
      // the next tick.
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.finishTrack();
      await Future<void>.delayed(Duration.zero);
      final seeksBefore = fake.seekCount;

      await engine.toggle();

      expect(fake.seekCount, seeksBefore, reason: 'a bare toggle seeks nowhere');
      expect(engine.ended, isFalse);
    });

    test('stop clears the position and leaves nothing playing', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      expect(engine.playing, isTrue, reason: 'the control: it is playing');
      await router.handle(MediaKey.stop);
      expect(fake.lastSeek, Duration.zero);
      expect(engine.playing, isFalse);
    });

    test('an empty player ignores play instead of pretending', () async {
      await router.handle(MediaKey.play);
      expect(engine.playing, isFalse);
      expect(fake.seekCount, 0);
    });

    test('volume keys move the level by the step, clamped', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      final start = engine.volume;
      await router.handle(MediaKey.volumeDown);
      expect(engine.volume, closeTo(start - mediaKeyVolumeStep, 1e-9));
      await router.handle(MediaKey.volumeUp);
      expect(engine.volume, closeTo(start, 1e-9));
    });

    test('next is ignored on a one-track queue', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      final opens = fake.openLog.length;
      await router.handle(MediaKey.next);
      expect(fake.openLog.length, opens);
    });
  });
}
