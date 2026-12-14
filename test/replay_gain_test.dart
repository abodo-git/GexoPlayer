// ReplayGain, parsed out of the tags mpv already read.
//
// The feature was withdrawn once (2026-12-07) because it did nothing while
// every test passed: the read happened before mpv had parsed the file, and an
// empty read looked exactly like a file with no ReplayGain tags. What comes
// back first is the parsing, on its own, with the rule the removal taught: a
// tag that cannot be read gives no gain - never a zero, and never a guess.
//
// Nothing here applies a gain. The engine wiring and its switch are the next
// commit, so this file cannot claim the feature works on a device.

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/replay_gain.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  group('reading mpv metadata', () {
    test('both gains come out of the text mpv hands back', () {
      final tags = gxParseReplayGainMetadata(
        'REPLAYGAIN_TRACK_GAIN: -6.20 dB\n'
        'REPLAYGAIN_ALBUM_GAIN: -5.00 dB\n'
        'REPLAYGAIN_TRACK_PEAK: 0.988\n'
        'Title: Amber\n',
      );
      expect(tags.trackGainDb, closeTo(-6.20, 0.001));
      expect(tags.albumGainDb, closeTo(-5.00, 0.001));
      expect(tags.trackPeak, closeTo(0.988, 0.0001));
    });

    test('keys are matched whatever case the file used', () {
      final tags =
          gxParseReplayGainMetadata('replaygain_track_gain: +1.5 dB\n');
      expect(tags.trackGainDb, closeTo(1.5, 0.001));
    });

    test('no tags at all is no gain, not a gain of zero', () {
      // The whole reason the feature lied once. Zero is a value; absence is
      // not, and applying a value nothing supplied is how a level gets
      // invented.
      expect(gxParseReplayGainMetadata('Title: Amber\n').isEmpty, isTrue);
      expect(gxParseReplayGainMetadata(null).isEmpty, isTrue);
      expect(gxParseReplayGainMetadata('').isEmpty, isTrue);
      expect(gxReplayGainDb(gxParseReplayGainMetadata('Title: Amber\n'),
          album: false), isNull);
    });

    test('a tag that cannot be read as a number is no gain', () {
      final tags = gxParseReplayGainMetadata('REPLAYGAIN_TRACK_GAIN: loud\n');
      expect(tags.trackGainDb, isNull);
      expect(gxReplayGainDb(tags, album: false), isNull);
    });
  });

  group('choosing a gain', () {
    test('album mode falls back to the track tag, and the other way round', () {
      final onlyTrack =
          gxParseReplayGainMetadata('REPLAYGAIN_TRACK_GAIN: -3.0 dB\n');
      expect(gxReplayGainDb(onlyTrack, album: true), closeTo(-3.0, 0.001));
      final onlyAlbum =
          gxParseReplayGainMetadata('REPLAYGAIN_ALBUM_GAIN: -4.0 dB\n');
      expect(gxReplayGainDb(onlyAlbum, album: false), closeTo(-4.0, 0.001));
    });

    test('a positive gain is held under the peak', () {
      // +6 dB on a master that already peaks near full scale clips, and
      // clipping sounds worse than being quiet.
      final held = gxClippedGainDb(6.0, 0.988);
      expect(held, lessThan(0.5));
      expect(gxClippedGainDb(-3.0, 0.988), closeTo(-3.0, 0.001),
          reason: 'a quieter gain is never raised by the peak');
      expect(gxClippedGainDb(6.0, null), closeTo(6.0, 0.001),
          reason: 'no peak means nothing to hold it back');
    });

    test('the factor is the dB, exactly', () {
      expect(gxGainFactor(0), closeTo(1.0, 1e-9));
      expect(gxGainFactor(-6.0206), closeTo(0.5, 1e-3));
    });
  });

  group('in the engine', () {
    late FakeBackend fake;
    late AudioEngine engine;
    setUp(() async {
      fake = FakeBackend();
      // checkFiles off: these tracks are paths, not files, and a missing-file
      // skip would take the engine down the other path before any of this.
      engine = AudioEngine(
        backend: fake,
        onChanged: () {},
        checkFiles: false,
      );
      // Push a known volume first: the engine only writes a volume when
      // something changes it, so without this the backend still holds its own
      // default and every number below would be measuring that instead.
      await engine.setVolume(0.8);
    });

    test('the tags are read after the length arrives, not at the open',
        () async {
      fake.properties['metadata'] =
          'REPLAYGAIN_TRACK_GAIN: -6.0206 dB\nREPLAYGAIN_TRACK_PEAK: 1.0\n';
      await engine.setReplayGain(true);
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      expect(fake.propertyReads, isNot(contains('metadata')),
          reason: 'at open there is nothing parsed to read');
      fake.emitDuration(const Duration(minutes: 3));
      // The read is an await chain of its own: give it real time to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.propertyReads, contains('metadata'));
      expect(engine.replayGainNote, contains('dB'));
      // Unity is 80 on the backend; half of that is the -6 dB gain.
      expect(fake.volume, closeTo(40, 0.5));
    });

    test('a file with no gain tag plays at unity, and says so', () async {
      fake.properties['metadata'] = 'Title: Amber\n';
      await engine.setReplayGain(true);
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.emitDuration(const Duration(minutes: 3));
      // The read is an await chain of its own: give it real time to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.volume, closeTo(80, 0.5), reason: 'no tag means no gain');
      expect(engine.replayGainNote, 'no gain tag');
    });

    test('a read that has not arrived yet is a failure, not a gain of zero',
        () async {
      fake.properties['metadata'] = 'REPLAYGAIN_TRACK_GAIN: -6.0206 dB\n';
      fake.notYetOnce.add('metadata');
      await engine.setReplayGain(true);
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.emitDuration(const Duration(minutes: 3));
      // The read is an await chain of its own: give it real time to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.volume, closeTo(80, 0.5),
          reason: 'an empty read is not a quiet track and not a loud one');
      expect(engine.replayGainNote, contains('not there yet'));
    });

    test('the next track does not inherit the last one\'s gain', () async {
      fake.properties['metadata'] = 'REPLAYGAIN_TRACK_GAIN: -6.0206 dB\n';
      await engine.setReplayGain(true);
      await engine.addTracks([
        GxTrack('/a.mp3', 'A'),
        GxTrack('/b.mp3', 'B'),
      ]);
      fake.emitDuration(const Duration(minutes: 3));
      // The read is an await chain of its own: give it real time to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.volume, closeTo(40, 0.5));
      fake.properties.remove('metadata');
      await engine.playIndex(1);
      expect(engine.replayGainNote, isNull, reason: 'a new track starts clean');
      expect(fake.volume, closeTo(80, 0.5),
          reason: 'the previous track\'s gain is not this track\'s gain');
    });

    test('switched off, no gain is applied and nothing is read', () async {
      fake.properties['metadata'] = 'REPLAYGAIN_TRACK_GAIN: -6.0206 dB\n';
      await engine.addTracks([GxTrack('/a.mp3', 'A')]);
      fake.emitDuration(const Duration(minutes: 3));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.propertyReads, isNot(contains('metadata')),
          reason: 'off is off: no read, no gain, nothing to explain');
      expect(fake.volume, closeTo(80, 0.5));
    });
  });
}
