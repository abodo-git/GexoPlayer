import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';

/// The setting the fade will read, before anything plays by it.
///
/// Off by default, because a player that starts blending tracks nobody asked it
/// to blend is the fastest way to make someone stop using it. Bounded at the
/// top, because a fade long enough to swallow half a track is not a blend.
void main() {
  test('a crossfade is off until it is asked for', () async {
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    expect(engine.crossfade, Duration.zero);
    expect(engine.crossfadeCurve.isOff, isTrue);
  });

  test('a set fade is what the engine reports', () async {
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(milliseconds: 1500));
    expect(engine.crossfade, const Duration(milliseconds: 1500));
    expect(engine.crossfadeCurve.isOff, isFalse);
  });

  test('a negative fade is off, and a long one is bounded', () async {
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    addTearDown(engine.dispose);
    await engine.setCrossfade(const Duration(seconds: -2));
    expect(engine.crossfade, Duration.zero);
    await engine.setCrossfade(const Duration(minutes: 5));
    expect(engine.crossfade, AudioEngine.maxCrossfade);
  });
}
