import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/replay_gain.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  const metadata = 'filename: /m/a.mp3\n'
      'REPLAYGAIN_TRACK_GAIN: -6.00 dB\n'
      'REPLAYGAIN_ALBUM_GAIN: -3.00 dB\n'
      'REPLAYGAIN_TRACK_PEAK: 0.988\n';

  group('the tags mpv hands back', () {
    test('a gain is a number, with or without dB', () {
      expect(gxParseGainDb('-6.00 dB'), -6.0);
      expect(gxParseGainDb('+2.5'), 2.5);
      expect(gxParseGainDb('0'), 0.0);
      expect(gxParseGainDb('nonsense'), isNull);
      expect(gxParseGainDb(null), isNull);
    });

    test('track and album gains are read apart', () {
      final t = gxParseReplayGainMetadata(metadata);
      expect(t.trackGainDb, -6.0);
      expect(t.albumGainDb, -3.0);
      expect(t.trackPeak, 0.988);
      expect(gxParseReplayGainMetadata(null).isEmpty, isTrue);
      expect(gxParseReplayGainMetadata('artist: someone').isEmpty, isTrue);
    });

    test('a file with only one of the two is still levelled', () {
      const onlyTrack = 'REPLAYGAIN_TRACK_GAIN: -5.00 dB';
      final t = gxParseReplayGainMetadata(onlyTrack);
      expect(gxReplayGainDb(t, album: true), -5.0);
      expect(gxReplayGainDb(t, album: false), -5.0);
    });

    test('a gain that would clip is lowered to the peak', () {
      expect(gxClippedGainDb(6, 0.98), closeTo(0.1755, 0.01));
      expect(gxClippedGainDb(6, 0.4), 6);
      expect(gxClippedGainDb(-6, 0.99), -6);
      expect(gxClippedGainDb(6, null), 6);
      expect(gxClippedGainDb(6, 0), 6);
    });

    test('dB becomes a multiplier', () {
      expect(gxGainFactor(0), closeTo(1.0, 1e-9));
      expect(gxGainFactor(-6), closeTo(0.5012, 0.001));
      expect(gxGainFactor(6), closeTo(1.9953, 0.001));
    });
  });

  group('the engine', () {
    late FakeBackend fake;
    late AudioEngine e;

    setUp(() {
      fake = FakeBackend()..properties['metadata'] = metadata;
      e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    });

    /// The volume the engine asks for with ReplayGain off, which is the base
    /// every other case is a multiplier of. Asserting against this rather than
    /// against 100 keeps the test about the gain and not about whatever the EQ
    /// preamp happens to be.
    Future<double> baseline() async {
      await e.addTracks([GxTrack('/m/a.mp3', 'A')]);
      await e.playIndex(0);
      return fake.volume;
    }

    test('album mode multiplies the volume by the album gain', () async {
      final base = await baseline();
      await e.setReplayGain(GxReplayGain.album);
      expect(fake.volume, closeTo(base * gxGainFactor(-3), 0.01));
    });

    test('track mode multiplies the volume by the track gain', () async {
      final base = await baseline();
      await e.setReplayGain(GxReplayGain.track);
      expect(fake.volume, closeTo(base * gxGainFactor(-6), 0.01));
    });

    test('off is unity, and a file with no tags is left alone', () async {
      final base = await baseline();
      expect(fake.volume, closeTo(base, 0.01));
      fake.properties['metadata'] = 'artist: nobody';
      await e.setReplayGain(GxReplayGain.album);
      await e.playIndex(0);
      expect(fake.volume, closeTo(base, 0.01));
    });

    test('tags that arrive after open are picked up when the length lands',
        () async {
      // The real backend answers this empty until the file is parsed, and the
      // engine used to read it exactly once, at open, where it is empty. The
      // gain then stayed at unity and the level never moved - a failure that
      // looks like ReplayGain doing nothing rather than an error.
      fake.properties['metadata'] = '';
      final base = await baseline();
      await e.setReplayGain(GxReplayGain.track);
      expect(fake.volume, closeTo(base, 0.01),
          reason: 'nothing to apply before the tags are there');

      fake.properties['metadata'] = metadata;
      fake.emitDuration(const Duration(minutes: 3, seconds: 20));
      await Future<void>.delayed(Duration.zero);
      expect(fake.volume, closeTo(base * gxGainFactor(-6), 0.01),
          reason: 'the tags arrived and the length said the file was parsed');
    });

    test('a track change keeps the gain without touching the mode', () async {
      // The re-read has to happen on every track, not only the first: he
      // switches tracks constantly, and a gain that resets on a track change
      // reads as a second bug rather than the same one half fixed.
      fake.properties['metadata'] = metadata;
      final base = await baseline();
      await e.setReplayGain(GxReplayGain.track);
      expect(fake.volume, closeTo(base * gxGainFactor(-6), 0.01));

      await e.addTracks([GxTrack('/m/b.mp3', 'B')]);
      fake.properties['metadata'] = '';
      await e.playIndex(1);
      fake.properties['metadata'] = 'REPLAYGAIN_TRACK_GAIN: -12.00 dB\n';
      fake.emitDuration(const Duration(minutes: 4, seconds: 12));
      await Future<void>.delayed(Duration.zero);
      expect(fake.volume, closeTo(base * gxGainFactor(-12), 0.01),
          reason: 'the second track carries its own gain');
    });

    test('the album peak limits the album gain', () async {
      fake.properties['metadata'] = 'REPLAYGAIN_ALBUM_GAIN: +6.00 dB\n'
          'REPLAYGAIN_ALBUM_PEAK: 0.900\n';
      final base = await baseline();
      await e.setReplayGain(GxReplayGain.album);
      expect(fake.volume,
          closeTo(base * gxGainFactor(gxClippedGainDb(6, 0.9)), 0.01));
      expect(fake.volume, lessThan(base * gxGainFactor(6)));
    });

    test('the property that broke mpv is never written', () async {
      // His log: "Audio filter initialized failed!" - that is mpv building a
      // filter for the replaygain property in a build that has no such filter.
      await e.addTracks([GxTrack('/m/a.mp3', 'A')]);
      await e.setReplayGain(GxReplayGain.album);
      await e.playIndex(0);
      await e.restore(GxPlayerState()..replayGain = GxReplayGain.track);
      expect(fake.options.containsKey('replaygain'), isFalse);
    });
  });
}
