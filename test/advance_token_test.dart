import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

/// Moving to the next track has one owner, and it leaves a token.
///
/// The crossfade starts the next track before the current one ends, so the
/// advance happens earlier than the completion callback expects. When the real
/// end arrives, that callback must find the token spent and do nothing -
/// otherwise one track ending moves the queue twice and a listener loses a
/// track every time a fade runs.
///
/// The token is the file the advance was made from, and the completion names
/// the file it is about, so the refusal is a fact rather than a flag.
void main() {
  List<GxTrack> three() => [
        GxTrack('/a.mp3', 'A'),
        GxTrack('/b.mp3', 'B'),
        GxTrack('/c.mp3', 'C'),
      ];

  test('a completion advances once', () async {
    final fake = FakeBackend();
    final engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    addTearDown(engine.dispose);
    await engine.addTracks(three());
    expect(engine.playlist.current?.path, '/a.mp3');

    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(engine.playlist.current?.path, '/b.mp3');
  });

  test('a late completion for the track already advanced from is refused',
      () async {
    final fake = FakeBackend();
    final engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    addTearDown(engine.dispose);
    await engine.addTracks(three());

    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(engine.playlist.current?.path, '/b.mp3');

    // The same file reports its end again, after the advance it caused. This
    // is what a crossfade produces, because it advances before the end.
    fake.finishTrackLate('/a.mp3');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(engine.playlist.current?.path, '/b.mp3',
        reason: 'one file ended, so one track was consumed');
  });
}
