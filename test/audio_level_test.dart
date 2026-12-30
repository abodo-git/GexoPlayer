import 'dart:io';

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

  // Windows has no measuring filter: mpv there fails the graph and the track
  // with it, so the engine does not offer one at all (audio_engine.dart,
  // _setLevelFilter). The meter's own arithmetic is tested above and is the
  // same everywhere; what follows is the wiring, and on Windows the wiring is
  // "nothing is put in the chain and nothing is read".
  final onWindows = Platform.isWindows;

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
      if (onWindows) {
        expect(fake.filter, isNot(contains('astats')),
            reason: 'the meter is not offered on Windows: the graph cannot be '
                'built there and a track is worth more than a bar');
        expect(fake.filter, isNot(contains(AudioEngine.levelFilterLabel)));
        await sub.cancel();
        return;
      }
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

    test('the engine reads the property a real mpv publishes', () async {
      // Proved by tool/level-source-probe.sh on a runner with mpv: a labelled
      // astats filter answers on `<label>/lavfi.astats.Overall.RMS_level`, and
      // on nothing under `<label>/Overall/RMS_level`. This asserts the exact
      // name, because a wrong name reads null and a null reads as silence.
      expect(
        AudioEngine.levelProperty(),
        'af-metadata/gxlevel/lavfi.astats.Overall.RMS_level',
      );

      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      final sub = engine.level.listen((_) {});
      // One poll interval, so the timer has actually asked for a reading.
      await Future<void>.delayed(AudioEngine.levelPoll * 1.5);
      if (onWindows) {
        expect(fake.propertyReads, isEmpty,
            reason: 'no filter is in the chain, so there is no reading to ask '
                'for and nothing that can crash the player');
        await sub.cancel();
        return;
      }
      expect(fake.propertyReads, contains(AudioEngine.levelProperty()));
      expect(
        fake.propertyReads,
        isNot(contains('af-metadata/gxlevel/Overall/RMS_level')),
        reason: 'the shape mpv does not publish must not come back',
      );
      await sub.cancel();
    });

    test('a reading that has not arrived yet is not a reading of silence',
        () async {
      // The first poll after a track starts can come back empty, because mpv
      // answers before it has parsed anything. The meter has to record that as
      // a failed read and keep falling rather than treat it as a number - and
      // the fake had to be able to say "not yet" before this could be checked.
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.properties[AudioEngine.levelProperty()] = '-6.0';
      fake.notYetOnce.add(AudioEngine.levelProperty());
      final seen = <double>[];
      final sub = engine.level.listen(seen.add);
      await Future<void>.delayed(AudioEngine.levelPoll * 1.5);
      if (onWindows) {
        // The stream still ticks - a meter with no reading is a bar at zero -
        // but nothing is asked of mpv, which is the rule: there is no filter
        // there to read and the property read is what took the process down.
        expect(seen, everyElement(0.0),
            reason: 'the bar stays at zero: no reading ever arrives');
        expect(fake.propertyReads, isEmpty,
            reason: 'the meter is not offered on Windows');
        await sub.cancel();
        return;
      }
      expect(fake.propertyReads, contains(AudioEngine.levelProperty()));
      expect(engine.meter.lastReadFailed, isTrue,
          reason: 'an empty answer is a failed read, not silence');
      await Future<void>.delayed(AudioEngine.levelPoll * 1.5);
      expect(engine.meter.lastReadFailed, isFalse,
          reason: 'the next read answers, and the meter says so');
      expect(engine.meter.level, greaterThan(0),
          reason: 'and the bar has a height to draw');
      await sub.cancel();
    });

    test('the label in the path is the label in the chain', () async {
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      final sub = engine.level.listen((_) {});
      await Future<void>.delayed(Duration.zero);
      final chainLabel = RegExp(r'@([A-Za-z0-9_]+):lavfi').firstMatch(fake.filter)?.group(1);
      final pathLabel =
          AudioEngine.levelProperty().split('/')[1];
      if (onWindows) {
        expect(chainLabel, isNull,
            reason: 'no measuring filter is put in the chain on Windows');
        expect(pathLabel, 'gxlevel');
        await sub.cancel();
        return;
      }
      expect(chainLabel, isNotNull, reason: 'the measuring filter carries a label');
      expect(pathLabel, chainLabel, reason: 'one name for the filter and its metadata');
      await sub.cancel();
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
      if (onWindows) {
        expect(fake.filter, isNot(contains('astats')),
            reason: 'the equaliser is the whole chain on Windows');
        await sub.cancel();
        return;
      }
      expect(fake.filter, contains('astats'));

      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(fake.filter, contains('equalizer='), reason: 'the meter left, the EQ stayed');
      expect(fake.filter, isNot(contains('astats')));
    });
  });
}
