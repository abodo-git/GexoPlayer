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
import 'package:gexoplayer/core/replay_gain.dart';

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
}
