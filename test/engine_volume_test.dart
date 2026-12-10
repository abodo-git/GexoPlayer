import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

/// `setVolume` lifts the mute when the level it is given is above zero. The
/// media key rules layer states its unmute explicitly instead of relying on
/// this, so the rule is written down here and held by a test rather than left
/// as a side effect for the next caller to discover.
void main() {
  late FakeBackend fake;
  late AudioEngine engine;

  setUp(() {
    fake = FakeBackend();
    engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
  });

  test('a level above zero lifts the mute', () async {
    await engine.addTracks([GxTrack('/a.mp3', 'A')]);
    await engine.toggleMute();
    expect(engine.muted, isTrue, reason: 'the control: it is muted');

    await engine.setVolume(0.5);

    expect(engine.muted, isFalse);
    expect(engine.volume, closeTo(0.5, 1e-9));
  });

  test('a level of zero leaves the mute alone', () async {
    await engine.addTracks([GxTrack('/a.mp3', 'A')]);
    await engine.toggleMute();
    await engine.setVolume(0);

    expect(engine.muted, isTrue, reason: 'zero is not a request to hear it');
  });

  test('an unmuted player stays unmuted', () async {
    await engine.addTracks([GxTrack('/a.mp3', 'A')]);
    expect(engine.muted, isFalse);
    await engine.setVolume(0.3);
    expect(engine.muted, isFalse);
  });
}
