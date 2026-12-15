import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/play_count.dart';
import 'package:gexoplayer/core/state.dart';

import 'support.dart';

/// The tests for `docs/PLAY_COUNTS.md`, written against the document.
///
/// Each group names the sentence it is proving, so a change of mind about what
/// a play is starts in the document and lands here as a failing test rather
/// than the other way round.
void main() {
  GxPlayCounter counter(String path, {Duration? length}) =>
      GxPlayCounter()..started(path, length: length);

  group('a play is 30 seconds in, or half the track', () {
    test('29 seconds is not a play, 30 is', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 29)), isFalse);
      expect(c.tick('/a.mp3', const Duration(seconds: 30)), isTrue);
    });

    test('a short track counts at half its length', () {
      final c = counter('/short.mp3', length: const Duration(seconds: 20));
      expect(c.threshold, const Duration(seconds: 10));
      expect(c.tick('/short.mp3', const Duration(seconds: 9)), isFalse);
      expect(c.tick('/short.mp3', const Duration(seconds: 10)), isTrue);
    });

    test('an unknown length counts at 30 seconds', () {
      final c = counter('/unknown.mp3');
      expect(c.threshold, const Duration(seconds: 30));
      expect(c.tick('/unknown.mp3', const Duration(seconds: 29)), isFalse);
      expect(c.tick('/unknown.mp3', const Duration(seconds: 30)), isTrue);
    });

    test('non-positive lengths do not turn a position of zero into a play', () {
      const path = '/short.mp3';
      for (final unmeasured in [Duration.zero, const Duration(seconds: -1)]) {
        final c = counter(path, length: unmeasured);
        expect(c.threshold, const Duration(seconds: 30));
        expect(c.tick(path, Duration.zero), isFalse);
        c.learnedLength(path, const Duration(seconds: 20));
        c.learnedLength(path, unmeasured);
        expect(c.threshold, const Duration(seconds: 10),
            reason: 'a placeholder must not replace a known length');
        expect(c.tick(path, const Duration(seconds: 9)), isFalse);
        expect(c.tick(path, const Duration(seconds: 10)), isTrue);
      }
    });

    test('seeking past the threshold counts', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(minutes: 2)), isTrue);
    });
  });

  group('skipping does not count', () {
    test('four seconds then next is nothing', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 4)), isFalse);
      c.started('/b.mp3', length: const Duration(minutes: 4));
      expect(c.counted, isFalse);
      expect(c.tick('/b.mp3', const Duration(seconds: 3)), isFalse);
    });
  });

  group('one start is one play', () {
    test('pausing and resuming does not count twice', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 31)), isTrue);
      expect(c.tick('/a.mp3', const Duration(seconds: 40)), isFalse);
      expect(c.tick('/a.mp3', const Duration(minutes: 3)), isFalse);
    });

    test('starting the same track again counts again', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 31)), isTrue);
      c.started('/a.mp3', length: const Duration(minutes: 4));
      expect(c.counted, isFalse, reason: 'a second start is a second play');
      expect(c.tick('/a.mp3', const Duration(seconds: 31)), isTrue);
    });
  });

  group('finishing counts even if the threshold was never crossed', () {
    test('a track that reached its end was listened to', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 2)), isFalse);
      expect(c.finished('/a.mp3'), isTrue);
    });

    test('and it does not count twice after a threshold play', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/a.mp3', const Duration(seconds: 31)), isTrue);
      expect(c.finished('/a.mp3'), isFalse);
    });
  });

  group('nothing is counted by accident', () {
    test('a position from another track does not count this one', () {
      final c = counter('/a.mp3', length: const Duration(minutes: 4));
      expect(c.tick('/b.mp3', const Duration(minutes: 3)), isFalse);
      expect(c.counted, isFalse);
    });

    test('a fresh counter counts nothing until a start', () {
      // A restored session is a queue, not a play.
      final c = GxPlayCounter();
      expect(c.tick('/a.mp3', const Duration(minutes: 2)), isFalse);
      expect(c.counted, isFalse);
    });
  });
  test('the wiring counts at the threshold, not at the start', () async {
    // The document says a play is listening, not starting. This is the wiring
    // the page uses, tested without a widget so the shipped path is the one
    // under test.
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    bindPlayCounting(engine, () => lib, GxPlayCounter());
    final tracks = demoTracks();
    engine.playlist.add(tracks);
    await engine.playIndex(0);
    final first = tracks.first.path;

    fake.emitPosition(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays[first] ?? 0, 0, reason: 'five seconds is not a play');

    fake.emitPosition(const Duration(seconds: 31));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays[first], 1, reason: 'thirty-one seconds is one play');

    fake.emitPosition(const Duration(seconds: 90));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays[first], 1, reason: 'and it is still one play');
  });

  test('only a counted play notifies the library that history changed', () async {
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    var notifications = 0;
    bindPlayCounting(engine, () => lib, GxPlayCounter(),
        onChanged: () => notifications++);
    final tracks = demoTracks();
    engine.playlist.add(tracks);
    await engine.playIndex(0);
    fake.emitPosition(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    await engine.next();
    expect(lib.plays, isEmpty);
    expect(notifications, 0, reason: 'starting and skipping wrote no history');

    fake.emitPosition(const Duration(seconds: 31));
    fake.emitPosition(const Duration(seconds: 32));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, {tracks[1].path: 1});
    expect(notifications, 1, reason: 'one history change needs one notification');
  });

  test('a length learned during playback updates the counting threshold',
      () async {
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    bindPlayCounting(engine, () => lib, GxPlayCounter());
    final track = demoTracks().last;
    expect(track.duration, isNull);
    engine.playlist.add([track]);
    await engine.playIndex(0);

    fake.emitDuration(const Duration(seconds: 20));
    fake.emitPosition(const Duration(seconds: 9));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, isEmpty);
    fake.emitPosition(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, {track.path: 1});

    fake.emitDuration(const Duration(seconds: 18));
    fake.emitPosition(const Duration(seconds: 11));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, {track.path: 1}, reason: 'a new length is not a new start');
  });

  test('completion records the finished track even when the queue advances',
      () async {
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    bindPlayCounting(engine, () => lib, GxPlayCounter());
    final tracks = demoTracks().take(2).toList();
    for (final track in tracks) {
      lib.entries[track.path] = GxEntry(track.path, track.title);
    }
    engine.playlist.add(tracks);
    await engine.playIndex(0);
    expect(lib.plays, isEmpty);

    // No position reached the counting threshold before the end event.
    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);
    expect(fake.opened, tracks.last.path);
    expect(lib.plays, {tracks.first.path: 1});
    expect(lib.recent, [tracks.first.path]);
  });

  test('pressing play after restore counts once, not once per resume', () async {
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    bindPlayCounting(engine, () => lib, GxPlayCounter());
    final track = demoTracks().first;
    await engine.restore(
      GxPlayerState()..tracks = [track.path]..index = 0,
      resolve: (_) => track,
    );
    fake.emitPosition(const Duration(seconds: 40));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, isEmpty, reason: 'restoring the queue is not playback');

    await engine.toggle();
    fake.emitPosition(const Duration(seconds: 41));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, {track.path: 1});

    await engine.toggle();
    await engine.toggle();
    fake.emitPosition(const Duration(seconds: 42));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, {track.path: 1}, reason: 'resume is not a new start');
  });

  test('a restored queue counts nothing until a track starts', () async {
    final lib = GxLibrary();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    bindPlayCounting(engine, () => lib, GxPlayCounter());
    engine.playlist.add(demoTracks());
    // The queue is loaded and the app has just opened: a position arrives from
    // the restored session. That is not listening.
    fake.emitPosition(const Duration(minutes: 2));
    await Future<void>.delayed(Duration.zero);
    expect(lib.plays, isEmpty);
  });
}
