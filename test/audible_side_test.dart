import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';

/// "Which side is audible" is one door, and this names it.
///
/// The crossfade brings a second player: two decoders, one fading in while the
/// other fades out. The moment there are two, every reader of the player's
/// state has a question to answer - position, duration, playing, and every
/// driver: seek, speed, volume, the A-B loop, the sleep timer. If each one
/// answers it on its own, the app starts disagreeing with itself the first time
/// a fade overlaps a seek. So the answer lives in one place, `AudioEngine.
/// audible`, and everything goes through it.
///
/// This test is about the shape, not a bug: with one backend the door and the
/// backend are the same object, so it cannot fail today. It exists so that the
/// day a second backend arrives, the readers and drivers below are the list
/// that has to keep answering, and a bypass shows up here rather than as a
/// position that jumps at the join.
void main() {
  test('the readers report the side the engine plays through', () async {
    final fake = FakeBackend();
    final engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    addTearDown(engine.dispose);

    expect(engine.audible, same(fake),
        reason: 'one backend today, and it is the audible one');
    // The streams themselves are wrappers, so the assertion is that what the
    // audible side emits is what the engine reports.
    final seen = <Duration>[];
    final sub = engine.position.listen(seen.add);
    addTearDown(sub.cancel);
    fake.emitPosition(const Duration(seconds: 12));
    await Future<void>.delayed(Duration.zero);
    expect(seen, contains(const Duration(seconds: 12)),
        reason: 'the engine reports what the audible side emits');
  });

  test('the drivers land on the side the engine plays through', () async {
    final fake = FakeBackend();
    final engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    addTearDown(engine.dispose);

    await engine.seek(const Duration(seconds: 5));
    expect(fake.seeks, contains(const Duration(seconds: 5)),
        reason: 'a seek goes to the audible side');
    await engine.setSpeed(1.5);
    expect(fake.speed, 1.5, reason: 'so does the speed');
    await engine.setVolume(0.5);
    expect(fake.volume, closeTo(50, 1), reason: 'and the volume');
    // The A-B loop is set through the engine's own loop points rather than a
    // single call, so it is asserted where it is driven, not here.
  });
}
