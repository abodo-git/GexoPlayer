import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

/// The fade, wired: two sides, one ramp, and the handover.
///
/// The audible judgement is not here. What is held is that when the position
/// enters the window the next track opens on the *other* side, that the side
/// fading in starts silent and rises while the other falls, and that the side
/// which rose is the one the engine calls audible afterwards.
/// A decoder that refuses the file it is given, the way mpv does when it will
/// not parse one: the open itself throws.
class _RefusingBackend extends FakeBackend {
  @override
  Future<void> open(String path, {bool play = true}) async {
    throw const FileSystemException('the decoder refused the file');
  }
}

/// Takes the file it is given and then reports that playback failed, which is
/// what mpv does with a file it parses and then cannot play.
class _FailsAfterOpenBackend extends FakeBackend {
  @override
  Future<void> open(String path, {bool play = true}) async {
    await super.open(path, play: play);
    emitError('Failed to open $path');
  }
}

/// Takes its first file and then reports that playback failed, and takes every
/// file after that: the case where a decoder failed on one file and not on the
/// next, which is what a mark that outlived the failure would hide.
class _FailsOnceAfterOpenBackend extends FakeBackend {
  bool done = false;

  @override
  Future<void> open(String path, {bool play = true}) async {
    await super.open(path, play: play);
    if (!done) {
      done = true;
      emitError('Failed to open $path');
    }
  }
}

/// Refuses the first file it is given and takes the rest, so a fade that was
/// abandoned can be followed by one that works.
class _RefusesOnceBackend extends FakeBackend {
  bool refused = false;

  @override
  Future<void> open(String path, {bool play = true}) async {
    if (!refused) {
      refused = true;
      throw const FileSystemException('the decoder refused the file');
    }
    return super.open(path, play: play);
  }
}

void main() {
  List<GxTrack> three() => [
        GxTrack('/a.mp3', 'A'),
        GxTrack('/b.mp3', 'B'),
        GxTrack('/c.mp3', 'C'),
      ];

  test('inside the window the next track opens on the other side, silently',
      () async {
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    expect(first.opened, '/a.mp3');
    expect(second.opened, isNull, reason: 'no second decoder until a fade');

    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    // Two seconds before the end is outside a 200ms window.
    first.emitPosition(const Duration(seconds: 7));
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, isNull, reason: 'too early to blend');

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3',
        reason: 'the next track opens on the other side');
    expect(second.volume, lessThan(1),
        reason: 'the side fading in starts silent: with the ramp at one write '
            'per millisecond the first gain lands within a few milliseconds, '
            'so it is under 1% of the app volume rather than at it');
  });

  test('the side that faded in becomes the audible one', () async {
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 100));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    first.emitPosition(const Duration(milliseconds: 9950));
    // Long enough for the ramp to run out and the handover to happen.
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(engine.audible, same(second),
        reason: 'the engine reports the side it is now playing through');
    expect(second.volume, greaterThan(0),
        reason: 'and it is no longer silent');
    expect(first.stops, greaterThan(0), reason: 'the old side is stopped');
  });

  test('with no way to make a second decoder there is no fade, just a cut',
      () async {
    final only = FakeBackend();
    final engine = AudioEngine(
      backend: only,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 100));
    await engine.addTracks(three());
    only.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    only.emitPosition(const Duration(milliseconds: 9950));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(engine.audible, same(only));
    expect(engine.playlist.current?.path, '/a.mp3',
        reason: 'nothing advanced: the track will end and cut, as before');
  });

  test('a seek into the window does not start a fade', () async {
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    await engine.seek(const Duration(milliseconds: 9900));
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(second.opened, isNull,
        reason: 'dragging to the end is not a request to blend');
  });

  test('a skip during the fade lands on the track that was coming, once',
      () async {
    // The fade has already taken the advance: the queue points at b and b is
    // opening on the spare while a is still the audible side. A skip here is
    // the person asking to leave a, and b is where they were already going -
    // so one press must not walk past b to c, and it must not leave the ramp
    // running into a side nobody will hear.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade opened the next track');

    await engine.next();
    await Future<void>.delayed(Duration.zero);

    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'one press is one track: the fade had already moved the queue');
    expect(second.opened, '/b.mp3',
        reason: 'the track that was coming is the one that plays');
    expect(first.opened, '/a.mp3',
        reason: 'the skip must not open a third file on the old side');
    expect(second.volume, greaterThan(50),
        reason: 'the skip ends the ramp: b is audible now, not at the 1% the '
            'ramp had reached');

    // And the end of a arriving afterwards must not advance again.
    first.finishTrack();
    await Future<void>.delayed(Duration.zero);
    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'the advance for a was already taken by the fade');
  });

  test('pausing mid-ramp stops both sides, not just the audible one', () async {
    // The ramp has two decoders playing: the one going down and the one coming
    // up. Pause used to reach only the audible side, so the track fading in
    // carried on into the room while the screen said paused.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade is running');
    expect(second.isPlaying, isTrue, reason: 'the incoming side is playing');

    await engine.toggle();
    await Future<void>.delayed(Duration.zero);

    expect(first.isPlaying, isFalse, reason: 'the side going down is paused');
    expect(second.isPlaying, isFalse,
        reason: 'and so is the side coming up: pause is about the room, not '
            'about which decoder is louder');

    await engine.toggle();
    await Future<void>.delayed(Duration.zero);
    expect(second.isPlaying, isTrue, reason: 'resuming resumes the fade');
  });

  test('a volume write during the fade keeps the ramp, on both sides', () async {
    // Two writers reach the volume during a ramp: the ramp itself and whoever
    // else writes one - the slider, mute, and the sleep timer's own fade,
    // which calls the same path. A plain write landed on the audible side at
    // full gain, undoing the ramp's outgoing gain, and never reached the
    // incoming side at all, so the sleep fade would come up on a track that
    // had not been faded down.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade is running');

    await engine.setVolume(0.5);
    await Future<void>.delayed(Duration.zero);

    expect(first.volume, lessThan(50),
        reason: 'the outgoing side keeps its ramp gain: half the app volume '
            'is not the same as half way through a fade');
    expect(second.volume, greaterThan(0),
        reason: 'and the incoming side gets the write too, scaled by its own '
            'gain, instead of being left behind');
  });

  test('the sleep fade reaches both sides of a running fade', () {
    // The sleep timer writes the volume itself, once a second, while it comes
    // down. A ramp running through those writes is the two-writer case: the
    // sleep fade's write has to land at the ramp's gain, and it has to reach
    // the side that is rising, or the room gets a track at a level the timer
    // never asked for.
    fakeAsync((a) {
      final first = FakeBackend();
      final second = FakeBackend();
      final engine = AudioEngine(
        backend: first,
        newBackend: () => second,
        onChanged: () {},
        checkFiles: false,
      );
      engine.setVolume(1.0);
      engine.setCrossfade(const Duration(seconds: 3));
      engine.addTracks(three());
      a.flushMicrotasks();
      first.emitDuration(const Duration(seconds: 10));
      a.flushMicrotasks();

      // Ten seconds of timer with a five second fade: from five seconds on the
      // volume comes down a step a second.
      engine.sleep.start(const Duration(seconds: 10));
      a.elapse(const Duration(seconds: 7));
      final atSeven = first.volume;
      expect(atSeven, lessThan(80),
          reason: 'the sleep fade is under way before the crossfade starts');

      first.emitPosition(const Duration(milliseconds: 9900));
      a.flushMicrotasks();
      expect(second.opened, '/b.mp3', reason: 'the ramp started');

      // A second later the sleep timer writes the volume again, mid-ramp.
      a.elapse(const Duration(milliseconds: 1200));
      expect(first.volume, lessThan(atSeven),
          reason: 'the outgoing side is the sleep fade times its ramp gain, '
              'not the sleep fade alone: the timer does not undo the ramp');
      expect(second.volume, greaterThan(0),
          reason: 'and the rising side is faded down with it');
      expect(second.volume, lessThan(atSeven),
          reason: 'it comes up under the sleep fade, not at full scale');
      engine.sleep.cancel();
    });
  });

  test('a fade whose incoming track will not open leaves the old one playing',
      () async {
    // The ramp is only worth starting if the other side can actually take the
    // track. When the decoder refuses it, swapping to that side leaves the
    // player on a decoder with nothing open, having stopped the track that was
    // playing, which is silence with the screen still saying it is playing.
    final first = FakeBackend();
    final second = _RefusingBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(first.stops, 0,
        reason: 'the track that was playing was never stopped: the fade had '
            'nothing to swap to');
    expect(first.isPlaying, isTrue,
        reason: 'it is still the audible side and it is still playing');
    expect(first.volume, greaterThan(50),
        reason: 'and its gain came back up: the ramp does not carry on into a '
            'side that never opened');
  });

  test('a fade abandoned by a refused open leaves the next one working',
      () async {
    // The abandoned fade leaves a spare that has nothing open and a queue that
    // has moved. If it also left the engine believing a fade was still running,
    // no later fade would ever start again - a silent player that looks fine.
    final first = FakeBackend();
    final second = _RefusesOnceBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks([
      GxTrack('/a.mp3', 'A'),
      GxTrack('/b.mp3', 'B'),
      GxTrack('/c.mp3', 'C'),
      GxTrack('/d.mp3', 'D'),
    ]);
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    // The first fade is refused and abandoned.
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(second.refused, isTrue, reason: 'the decoder refused the file');

    // The queue moved past the refused track, so the engine is on the next
    // one, on the audible side.
    final afterRefusal = engine.playlist.current?.path;
    expect(afterRefusal, isNot('/b.mp3'),
        reason: 'a refused file is passed over, not retried forever');
    expect(first.opened, afterRefusal,
        reason: 'and the track it passed to is open on the side that plays');

    // A second fade, from the track now playing, must actually run.
    first.emitDuration(const Duration(seconds: 10));
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(second.opened, isNotNull,
        reason: 'the second fade opened a track on the spare');
    expect(engine.playlist.current?.path, isNot(afterRefusal),
        reason: 'and the queue moved on, so the fade ran');
  });

  test('a seek during the fade lands on the track the screen is showing',
      () async {
    // The fade has taken the advance, so the queue and the screen are already
    // on the incoming track while the outgoing one is still the audible side.
    // A seek goes to whichever side the engine calls audible; mid-ramp that is
    // the track being left, so the drag moved the wrong decoder.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade is running');

    await engine.seek(const Duration(seconds: 3));

    expect(second.seeks, [const Duration(seconds: 3)],
        reason: 'the seek is about b, the track on screen');
    expect(first.seeks, isEmpty,
        reason: 'and the track being left is not moved');
  });

  test('turning the setting off mid-ramp does not jump the ramp', () async {
    // The ramp's gains are read from the current setting on every volume
    // write. Turning the setting off (or changing its length) mid-ramp changes
    // the curve under a ramp that is half done, and the next write lands at
    // the wrong gain: a step in the middle of a fade.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(seconds: 2));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9000));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(second.opened, '/b.mp3', reason: 'the fade is running');
    final before = second.volume;
    expect(before, inInclusiveRange(1, 60),
        reason: 'part way up a two second ramp after 300 ms');

    await engine.setCrossfade(Duration.zero);
    await engine.setVolume(0.8);
    await Future<void>.delayed(Duration.zero);

    expect(second.volume, lessThan(70),
        reason: 'the ramp in flight keeps its own curve: the setting applies '
            'to the next fade, not to this one');
  });

  test('after one fade the engine still hears the side that is playing',
      () async {
    // The engine listens to a backend's position, length, completion and
    // errors. After the first handover the audible side is the other decoder,
    // so if only the original one is heard, the second track's end is never
    // seen: no second fade, and no advance when it finishes. The length is the
    // harder half of it - mpv states a file's length once, when it parses it,
    // and that happens while that side is still the one fading in.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks([
      GxTrack('/a.mp3', 'A'),
      GxTrack('/b.mp3', 'B'),
      GxTrack('/c.mp3', 'C'),
      GxTrack('/d.mp3', 'D'),
    ]);
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade opened b on the spare');
    // b is parsed on the decoder that is fading in, which is where its length
    // is stated and the only time it is stated.
    second.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.playlist.current?.path, '/b.mp3', reason: 'first fade done');
    expect(second.isPlaying, isTrue, reason: 'b is on the second decoder');

    // b plays on the second decoder and reaches its own window.
    second.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.playlist.current?.path, '/c.mp3',
        reason: 'the engine saw b reach its window and faded into c');
    expect(first.opened, '/c.mp3',
        reason: 'c opens on the decoder that is free, the original one');
  });

  test('a track shorter than the fade is a cut, and leaves nothing open',
      () async {
    // A track with no room for a ramp never opens the window, so nothing is
    // ever opened on a spare. It ends the way it always did: the queue moves by
    // one, on the side that is already playing, at the level it was already at.
    // A cut is only a cut if nothing is left running behind it.
    final first = FakeBackend();
    final second = FakeBackend();
    var made = 0;
    final engine = AudioEngine(
      backend: first,
      newBackend: () {
        made++;
        return second;
      },
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks([
      GxTrack('/short.mp3', 'Short'),
      GxTrack('/b.mp3', 'B'),
      GxTrack('/c.mp3', 'C'),
    ]);
    first.emitDuration(const Duration(milliseconds: 150));
    await Future<void>.delayed(Duration.zero);
    // Every tick of a 150ms track is inside a 200ms window, and not one of them
    // may start a fade.
    first.emitPosition(const Duration(milliseconds: 50));
    await Future<void>.delayed(Duration.zero);
    first.emitPosition(const Duration(milliseconds: 140));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(made, 0, reason: 'no second decoder for a track with no room');
    expect(engine.playlist.current?.path, '/short.mp3');

    final level = first.volume;
    first.finishTrack();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'the queue moved by one');
    expect(first.opened, '/b.mp3',
        reason: 'the next track opens where the last one played');
    expect(engine.audible, same(first), reason: 'the audible side did not move');
    expect(first.volume, closeTo(level, 0.001),
        reason: 'no jump across the cut: the same level either side');
    expect(second.openLog, isEmpty, reason: 'nothing was left open on the spare');
    expect(second.isPlaying, isFalse);
    expect(second.volumeWrites, 0, reason: 'and nothing was written to it');
  });

  test('ten fades in a row: the queue moves each time, no decoder left running',
      () async {
    // One fade proves the handover happens. It does not prove the player comes
    // back for the next one: the side that is audible after a handover is the
    // one nobody had wired, so the second fade was the case that never ran.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 100));
    await engine.addTracks([
      for (var i = 0; i <= 10; i++) GxTrack('/t$i.mp3', 'T$i'),
    ]);
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    var side = first;
    for (var i = 0; i < 10; i++) {
      final next = identical(side, first) ? second : first;
      side.emitPosition(const Duration(milliseconds: 9950));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(next.opened, '/t${i + 1}.mp3',
          reason: 'fade ${i + 1} opened the next track on the other side');
      // The length arrives where the file was parsed: on the side fading in.
      next.emitDuration(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(engine.playlist.current?.path, '/t${i + 1}.mp3',
          reason: 'fade ${i + 1} moved the queue by exactly one');
      expect(engine.audible, same(next),
          reason: 'fade ${i + 1}: the side that rose is the audible one');
      expect(next.isPlaying, isTrue,
          reason: 'fade ${i + 1}: the audible side is playing');
      expect(side.isPlaying, isFalse,
          reason: 'fade ${i + 1}: the side handed over from is stopped');
      side = next;
    }
  });

  test('a failure on the side fading in aborts the fade, not the handover',
      () async {
    // The side fading in took the file and then failed on it. Handing over
    // anyway is the worst of the three outcomes: the screen says playing and
    // the room is silent, on a decoder with nothing to play. The fade has to
    // end there - the side that was playing keeps its gain and its place, the
    // failed side is stopped and dropped, and the failure is reported like any
    // other. Remove the abort and this test adopts the silent side.
    final first = FakeBackend();
    final second = _FailsAfterOpenBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(engine.audible, same(first),
        reason: 'the side that was playing is still the side being heard');
    expect(first.isPlaying, isTrue, reason: 'and it is still playing');
    expect(first.volume, greaterThan(50),
        reason: 'its gain came back: the ramp did not carry on into a side '
            'that failed');
    expect(second.stops, greaterThan(0), reason: 'the failed side was stopped');
    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'the queue stays on the file that failed, so the screen can say '
            'which file it was');
    expect(engine.playbackError, isNotNull,
        reason: 'and the failure is said out loud, not only written to the log: '
            'the audio playing one file while the queue shows another is only '
            'coherent if the person is told why');
    expect(first.opened, '/a.mp3',
        reason: 'the audio is still the track before the one that failed');

    // A press of next moves past the failed file. Retrying it would spend the
    // press on an answer the decoder has already given.
    await engine.next();
    expect(engine.playlist.current?.path, '/c.mp3',
        reason: 'next moves past the failed file rather than retrying it');
    expect(first.opened, '/c.mp3', reason: 'and opens it on the side that plays');
  });

  test('a file that will not play is marked on its track, and the mark clears',
      () async {
    // The mark is what tells a person which row it was. It goes on the track,
    // not on the engine as one message, because the row has to say so after the
    // message is gone - and it comes off when that file plays, because a mark
    // that outlived the failure is a lie about the file.
    final first = FakeBackend();
    final second = _FailsOnceAfterOpenBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    final tracks = [
      GxTrack('/a.mp3', 'A'),
      GxTrack('/b.mp3', 'B'),
      GxTrack('/c.mp3', 'C'),
    ];
    await engine.addTracks(tracks);
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'the queue stayed on the file that failed');
    expect(tracks[1].failed, isTrue,
        reason: 'the file that would not play is marked on its own track');
    expect(tracks[0].failed, isFalse,
        reason: 'the track that was playing is not marked');

    // Back to b and forward again: the decoder takes it this time, so the mark
    // has to come off.
    await engine.previous();
    await engine.next();
    expect(engine.playlist.current?.path, '/b.mp3');
    expect(tracks[1].failed, isFalse,
        reason: 'the file played, so the mark is gone');
  });

  test('a fade hands over to a side at the same speed and through the same '
      'filter', () async {
    // Speed and the equalizer's filter are set on the side being heard. A fade
    // opens the next track on the other side, so unless that side is given the
    // same two things, the ramp blends two different rates and the handover
    // drops the filter: the equalizer stops working and nothing puts it back.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setSpeed(1.5);
    engine.eq.enabled = true;
    engine.eq.bands[0] = 6;
    await engine.applyEq();
    final filter = first.filter;
    expect(filter, isNotEmpty,
        reason: 'the equalizer put a filter on the side being heard');

    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3');
    expect(second.speed, 1.5,
        reason: 'the side fading in plays at the rate the other side is playing '
            'at, or the ramp blends two speeds');
    expect(second.filter, filter,
        reason: 'and through the same filter, or the equalizer drops out in the '
            'middle of the fade');

    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.audible, same(second));
    expect(second.speed, 1.5,
        reason: 'and it is still at that rate after the handover');
    expect(second.filter, filter, reason: 'and still through the filter');
  });

  test('a resume point lands on the side that opened the track', () async {
    // A track long enough to have a resume point is a podcast or a mix, which is
    // exactly the kind of queue someone puts a crossfade on. The fade opens it
    // on the spare, and the resume seek has to go to that side: sent to the
    // audible one it moves the track that is being faded out, and the track
    // that arrives then starts at zero - a resume point lost, and a track the
    // person did not ask about moved.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    engine.resume['/b.mp3'] = 5000;
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(second.opened, '/b.mp3');
    expect(first.seeks, isEmpty,
        reason: 'the side being faded out was not seeked');
    expect(second.seeks, [const Duration(milliseconds: 5000)],
        reason: 'the resume seek went to the side that opened the track');
  });

  test('a meter turned on during a fade reaches the side that takes over',
      () async {
    // The measuring filter is in the chain the meter reads. Turning the meter on
    // rebuilds that chain, and a rebuild that lands on the audible side only
    // leaves the side about to be adopted without it - so at the handover the
    // meter is reading a decoder with nothing to read and goes blind, which
    // looks exactly like a quiet passage.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    // The fade starts with no meter listening.
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3');
    expect(second.filter, isNot(contains('astats')),
        reason: 'no meter was listening when the spare was given the file');

    // The meter is turned on in the middle of the ramp.
    final sub = engine.level.listen((_) {});
    await Future<void>.delayed(Duration.zero);
    if (Platform.isWindows) {
      // Windows has no measuring filter at all, so what this holds there is
      // that turning the meter on changes neither side's chain and the
      // handover still happens.
      expect(second.filter, isNot(contains('astats')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(engine.audible, same(second));
      await sub.cancel();
      return;
    }
    expect(second.filter, contains('astats'),
        reason: 'the side taking over has the measuring filter in its chain');

    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.audible, same(second));
    expect(second.filter, contains('astats'),
        reason: 'and the meter is still reading a filter after the handover');
    await sub.cancel();
  });

  test('emptying the queue during a fade stops both sides', () async {
    // Stop is about the room, the same as pause: clearing the queue while a fade
    // is running and stopping only the side being heard leaves the other one
    // playing a track nobody can see in a queue that no longer exists.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);

    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(second.opened, '/b.mp3', reason: 'the fade is in flight');
    expect(second.isPlaying, isTrue, reason: 'the side fading in is playing');

    await engine.clearPlaylist();
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(first.isPlaying, isFalse, reason: 'the side that was heard stopped');
    expect(second.isPlaying, isFalse,
        reason: 'and so did the side the fade was carrying the person to: an '
            'empty queue with one decoder still playing is silence the screen '
            'does not explain');
  });

  test('disposing the engine disposes the spare too', () async {
    // The spare is a decoder with a file open on it. An engine that disposes one
    // of its two decoders leaves the other alive for the life of the process,
    // and nothing in the suite would ever notice.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(second.opened, '/b.mp3', reason: 'the spare exists and has a file');
    final heardIsFirst = identical(engine.audible, first);
    final heard = heardIsFirst ? first : second;
    final spare = heardIsFirst ? second : first;

    await engine.dispose();

    expect(heard.disposes, 1, reason: 'the side being heard was disposed');
    expect(spare.disposes, 1,
        reason: 'and so was the spare: it is a decoder with a file open, and an '
            'engine that disposes one of its two leaves the other alive for the '
            'life of the process');
  });

  test('the spare is given the same backend options as the first decoder',
      () async {
    // gapless and prefetch are set on the decoder the engine is made with, and
    // the spare is made later, by newBackend. A decoder made without them is a
    // decoder that behaves differently from the one it replaces - which is the
    // shape of every defect this evening.
    final first = FakeBackend();
    final second = FakeBackend();
    final engine = AudioEngine(
      backend: first,
      newBackend: () => second,
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    expect(first.options['gapless-audio'], 'yes');
    expect(first.options['prefetch-playlist'], 'yes');

    await engine.setCrossfade(const Duration(milliseconds: 200));
    await engine.addTracks(three());
    first.emitDuration(const Duration(seconds: 10));
    await Future<void>.delayed(Duration.zero);
    first.emitPosition(const Duration(milliseconds: 9900));
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(second.opened, '/b.mp3', reason: 'the spare exists');
    expect(second.options['gapless-audio'], 'yes',
        reason: 'the spare was given the option the first decoder has');
    expect(second.options['prefetch-playlist'], 'yes');
  });
}
