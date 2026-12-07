import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';

/// The meter writes a filter into `af`. On a build without that filter the
/// player accepts the property, drops the chain, and then has no audio left -
/// so the switch has to refuse instead of taking the file down with it.
void main() {
  group('the level meter switch', () {
    test('turns on when the engine can honour it', () async {
      final fake = FakeBackend()..nextLevel = -12;
      final e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);

      expect(await e.setMeter(true), isTrue);
      expect(e.meter, isTrue);
      expect(fake.meterOn, isTrue);
      expect(await e.level(), -12);
    });

    test('refuses on an engine without the filter, and stays off', () async {
      final fake = FakeBackend()..meterAvailable = false;
      final e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);

      expect(await e.setMeter(true), isFalse);
      expect(e.meter, isFalse, reason: 'the switch must not read as on');
      expect(fake.meterOn, isFalse);
      expect(await e.level(), isNull);
    });

    test('refusing does not touch what is playing', () async {
      final fake = FakeBackend()
        ..meterAvailable = false
        ..volume = 0.6;
      await fake.playOrPause();
      final e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);

      expect(await e.setMeter(true), isFalse);
      expect(fake.isPlaying, isTrue, reason: 'playback is left alone');
      expect(fake.volume, 0.6, reason: 'the volume path is not the meter');
      expect(fake.meterOn, isFalse);
    });

    test('turning it off is always allowed', () async {
      final fake = FakeBackend()..nextLevel = -20;
      final e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);

      expect(await e.setMeter(true), isTrue);
      expect(await e.setMeter(false), isTrue);
      expect(e.meter, isFalse);
      expect(fake.meterOn, isFalse);
    });
  });
}
