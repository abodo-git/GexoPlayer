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
}
