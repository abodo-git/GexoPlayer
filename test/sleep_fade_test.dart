import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/sleep_timer.dart';
import 'package:gexoplayer/core/track.dart';


/// The sleep timer's last five seconds.
///
/// The timer fires while nobody is looking, which is the whole point of it, so
/// the two things that can go wrong there are both about what the player is left
/// in: a cut at full volume, and a volume that never comes back. Both are
/// measured here rather than trusted.

class _DelayedPauseBackend extends FakeBackend {
  final allowPause = Completer<void>();
  bool pauseRequested = false;

  @override
  Future<void> playOrPause() async {
    if (isPlaying) {
      pauseRequested = true;
      await allowPause.future;
    }
    await super.playOrPause();
  }
}

void main() {
  test('the final fade stays at zero until the backend pauses', () {
    fakeAsync((a) {
      final backend = _DelayedPauseBackend();
      final engine = AudioEngine(
        onChanged: () {},
        backend: backend,
        checkFiles: false,
      );
      engine.setVolume(0.8);
      engine.toggle();
      a.flushMicrotasks();
      expect(backend.isPlaying, isTrue);

      engine.sleep.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 10));
      expect(backend.pauseRequested, isTrue);
      expect(backend.isPlaying, isTrue, reason: 'the fake backend has not acknowledged the pause');
      expect(backend.volume, 0,
          reason: 'do not restore full volume while audio is still playing');

      backend.allowPause.complete();
      a.flushMicrotasks();
      expect(backend.isPlaying, isFalse);
      expect(backend.volume, closeTo(80, 0.001));
    });
  });

  test('the last seconds come down in steps, and the pause follows them', () {
    fakeAsync((a) {
      final fractions = <double>[];
      var fired = 0;
      final t = GxSleepTimer(
        fade: const Duration(seconds: 4),
        onFade: fractions.add,
        onFire: () => fired++,
      )..start(const Duration(seconds: 10));

      a.elapse(const Duration(seconds: 5));
      expect(fractions, isEmpty, reason: 'outside the fade window');

      a.elapse(const Duration(seconds: 5));
      expect(fired, 1);
      expect(fractions, [0.75, 0.5, 0.25, 0.0, 1.0],
          reason: 'down to nothing, then back to the user\'s level after the '
              'pause - a fade that stops at 0.25 is a cut with extra steps, and '
              'one that stays at 0 leaves the next play silent');
      expect(t.active, isFalse);
    });
  });

  test('an earlier pause cannot restore the volume during a new fade', () {
    fakeAsync((a) {
      final pendingPause = Completer<void>();
      final fractions = <double>[];
      final t = GxSleepTimer(
        fade: const Duration(seconds: 4),
        onFade: fractions.add,
        onFire: () => pendingPause.future,
      )..start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 10));
      expect(fractions.last, 0);

      t.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 8));
      expect(fractions.last, 0.5);
      pendingPause.complete();
      a.flushMicrotasks();
      expect(fractions.last, 0.5);
      t.cancel();
      expect(fractions.last, 1);
    });
  });

  test('a cancelled timer puts the volume back at once', () {
    fakeAsync((a) {
      final fractions = <double>[];
      final t = GxSleepTimer(
        fade: const Duration(seconds: 4),
        onFade: fractions.add,
        onFire: () {},
      )..start(const Duration(seconds: 10));

      a.elapse(const Duration(seconds: 8));
      expect(fractions.last, lessThan(1.0), reason: 'the fade is under way');

      t.cancel();
      expect(fractions.last, 1.0,
          reason: 'cancelling must not leave the player damped until someone '
              'touches the volume');
      a.elapse(const Duration(seconds: 10));
      expect(fractions.last, 1.0);
    });
  });

  test('a timer with no fade never touches the volume', () {
    fakeAsync((a) {
      final fractions = <double>[];
      final t = GxSleepTimer(onFade: fractions.add, onFire: () {});
      t.start(const Duration(seconds: 3));
      a.elapse(const Duration(seconds: 4));
      expect(t.active, isFalse);
      expect(fractions, isEmpty);
    });
  });

  test('a missing-file error after the sleep pause does not restart playback', () {
    fakeAsync((a) {
      final backend = FakeBackend();
      final engine = AudioEngine(onChanged: () {}, backend: backend,
          checkFiles: false);
      final first = GxTrack('/demo/sleep-first.mp3', 'First');
      final second = GxTrack('/demo/sleep-second.mp3', 'Second');
      engine.addTracks([first, second]);
      a.flushMicrotasks();
      expect(backend.isPlaying, isTrue);
      expect(backend.openLog, [first.path]);

      engine.sleep.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 10));
      expect(backend.isPlaying, isFalse);

      backend.emitError('Failed to open ${first.path}');
      a.flushMicrotasks();
      expect(first.missing, isTrue);
      expect(backend.openLog, [first.path], reason: 'no skip after the timer');
      expect(engine.playlist.current, same(first));
      expect(backend.isPlaying, isFalse);
    });
  });

  test('late track completion cannot advance the queue after a sleep pause', () {
    fakeAsync((a) {
      final backend = FakeBackend();
      final engine = AudioEngine(
        onChanged: () {},
        backend: backend,
        checkFiles: false,
      );
      final first = GxTrack('/demo/sleep-first.mp3', 'First');
      final second = GxTrack('/demo/sleep-second.mp3', 'Second');
      engine.addTracks([first, second]);
      a.flushMicrotasks();
      expect(backend.isPlaying, isTrue);
      engine.sleep.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 10));
      expect(backend.isPlaying, isFalse);

      backend.finishTrack();
      a.flushMicrotasks();
      expect(backend.openLog, [first.path]);
      expect(engine.playlist.current, same(first));
      expect(backend.isPlaying, isFalse);
    });
  });

  test('the engine takes the volume down and hands it back', () {
    fakeAsync((a) {
      final backend = FakeBackend();
      final engine = AudioEngine(
        onChanged: () {},
        backend: backend,
        checkFiles: false,
      );
      engine.setVolume(0.8);
      a.flushMicrotasks();
      expect(backend.volume, closeTo(80, 0.001));

      engine.toggle();
      a.flushMicrotasks();
      expect(engine.playing, isTrue, reason: 'something has to be playing');

      engine.sleep.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 8));
      a.flushMicrotasks();
      expect(backend.volume, closeTo(80 * 0.4, 0.001),
          reason: 'two of the five fading seconds left, so 0.4 of the volume');

      a.elapse(const Duration(seconds: 3));
      a.flushMicrotasks();
      expect(engine.sleep.active, isFalse);
      expect(engine.playing, isFalse, reason: 'the timer stops the music');
      expect(backend.volume, closeTo(80, 0.001),
          reason: 'and the volume is the user\'s again, not the fade\'s');
      expect(engine.volume, closeTo(0.8, 0.0001),
          reason: 'the user\'s own setting was never overwritten');
    });
  });
}
