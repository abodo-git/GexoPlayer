import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/audio_level.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  group('reading what mpv says', () {
    test('a number is a number, whatever it is wrapped in', () {
      expect(parseDbfs('-12.4'), closeTo(-12.4, 1e-9));
      expect(parseDbfs('  -6  '), closeTo(-6, 1e-9));
      expect(parseDbfs('RMS_level=-12.4'), closeTo(-12.4, 1e-9));
      expect(parseDbfs('-12.4 dB'), closeTo(-12.4, 1e-9));
      expect(parseDbfs('0'), 0);
    });

    test('silence markers are not zero, they are no reading', () {
      for (final t in ['inf', '-inf', 'NaN', 'null', '', '   ', 'n/a']) {
        expect(
          parseDbfs(t),
          isNull,
          reason: '"$t" must not read as a level',
        );
      }
    });

    test('dBFS maps to a bar height, and the ends are the ends', () {
      expect(levelFromDbfs(0), 1.0);
      expect(levelFromDbfs(gxLevelFloorDb), 0.0);
      expect(levelFromDbfs(-100), 0.0);
      expect(levelFromDbfs(6), 1.0);
      expect(levelFromDbfs(-30), closeTo(0.5, 1e-9));
    });
  });

  group('the meter', () {
    test('rises at once and falls slowly', () {
      final m = GxLevelMeter();
      final up = m.step(-6);
      expect(up, closeTo(levelFromDbfs(-6), 1e-9), reason: 'the rise is at once');
      final first = m.step(null);
      expect(first, lessThan(up));
      expect(
        first,
        greaterThan(up * 0.5),
        reason: 'one tick must not empty the bar',
      );
      var last = first;
      for (var i = 0; i < 60; i++) {
        last = m.step(null);
      }
      expect(last, 0, reason: 'it does reach zero, it just takes a moment');
    });

    test('a failed read is not silence', () {
      final m = GxLevelMeter();
      m.step(-6);
      m.step(null);
      expect(m.lastReadFailed, isTrue);
      m.step(-6);
      expect(m.lastReadFailed, isFalse);
    });

    test('the same level draws the same bars', () {
      final a = GxLevelMeter()..step(-12);
      final b = GxLevelMeter()..step(-12);
      expect(a.bars(9), b.bars(9));
      expect(a.bars(9).length, 9);
      expect(a.bars(0), isEmpty);
      // Nothing is ever a claim about a frequency: every bar is bounded.
      for (final v in a.bars(16)) {
        expect(v, inInclusiveRange(0.0, 1.0));
      }
    });

    test('a quiet track moves less than a loud one', () {
      final quiet = GxLevelMeter()..step(-50);
      final loud = GxLevelMeter()..step(-3);
      expect(loud.level, greaterThan(quiet.level));
      expect(
        loud.bars(9).reduce((a, b) => a > b ? a : b),
        greaterThan(quiet.bars(9).reduce((a, b) => a > b ? a : b)),
      );
    });
  });

  group('the engine only measures while someone is looking', () {
    late FakeBackend fake;
    late AudioEngine engine;

    setUp(() {
      fake = FakeBackend();
      engine = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    });

    test('listening puts the measuring filter in the chain, and leaving takes it out', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      await Future<void>.delayed(Duration.zero);
      expect(fake.filter, isNot(contains('astats')));

      final sub = engine.level.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(
        fake.filter,
        contains(AudioEngine.levelFilterLabel),
        reason: 'the meter cannot read a filter that is not in the chain',
      );
      expect(fake.filter, contains('astats'));

      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(fake.filter, isNot(contains('astats')));
    });

    test('the equaliser survives the meter coming and going', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      engine.eq.enabled = true;
      engine.eq.bands[0] = 6;
      await engine.applyEq();
      expect(fake.filter, contains('equalizer='));

      final sub = engine.level.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(fake.filter, contains('equalizer='), reason: 'one chain, both jobs');
      expect(fake.filter, contains('astats'));

      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(fake.filter, contains('equalizer='), reason: 'the meter left, the EQ stayed');
      expect(fake.filter, isNot(contains('astats')));
    });
  });
}
