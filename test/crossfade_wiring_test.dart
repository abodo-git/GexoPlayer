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
}
