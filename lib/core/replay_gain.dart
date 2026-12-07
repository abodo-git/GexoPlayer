import 'dart:math' as math;

/// ReplayGain, read from the tags mpv already parsed.
///
/// Why it is done here and not through mpv's own `replaygain` property: that
/// property builds an audio filter, and the libmpv build we ship has no such
/// filter. His log says it plainly -
///   PLAYBACK error on ...mp3: Audio filter initialized failed!
/// - and the track never starts at all. The gain itself is a number in the
/// file's tags, and applying it is multiplication: no filter, no dependency,
/// and it works on every mpv build there is.
///
/// mpv exposes the tags it read as the `metadata` property, so the parsing here
/// is only of the string mpv hands back. That keeps us out of ID3 and Vorbis
/// parsing, and it means any container mpv can open works.
class GxReplayGainTags {
  /// dB, as stored: negative is quieter. Null when the file has no such tag.
  final double? trackGainDb;
  final double? albumGainDb;
  final double? trackPeak;
  final double? albumPeak;

  const GxReplayGainTags({
    this.trackGainDb,
    this.albumGainDb,
    this.trackPeak,
    this.albumPeak,
  });

  bool get isEmpty => trackGainDb == null && albumGainDb == null;
}

/// One number out of a tag value such as `-6.00 dB` or `-6.5`.
double? gxParseGainDb(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'[-+]?\d+(?:\.\d+)?').firstMatch(raw);
  if (m == null) return null;
  final v = double.tryParse(m.group(0)!);
  if (v == null || v.isNaN || v.isInfinite) return null;
  return v;
}

/// The gain tags out of mpv's `metadata` property.
///
/// mpv answers with a node map rendered as text, one `KEY: value` per line, so
/// the keys are matched case-insensitively and the value is everything after
/// the first colon.
GxReplayGainTags gxParseReplayGainMetadata(String? metadata) {
  if (metadata == null || metadata.isEmpty) return const GxReplayGainTags();
  final values = <String, String>{};
  for (final line in metadata.split('\n')) {
    final i = line.indexOf(':');
    if (i <= 0) continue;
    final key = line.substring(0, i).trim().toUpperCase();
    values[key] = line.substring(i + 1).trim();
  }
  return GxReplayGainTags(
    trackGainDb: gxParseGainDb(values['REPLAYGAIN_TRACK_GAIN']),
    albumGainDb: gxParseGainDb(values['REPLAYGAIN_ALBUM_GAIN']),
    trackPeak: gxParseGainDb(values['REPLAYGAIN_TRACK_PEAK']),
    albumPeak: gxParseGainDb(values['REPLAYGAIN_ALBUM_PEAK']),
  );
}

/// The gain in dB to apply for a mode, or null when the file says nothing.
///
/// Album mode falls back to the track tag and the other way round: a file that
/// carries only one of the two should still be levelled rather than left out.
/// That is what mpv's own `replaygain-fallback` is for, done here in one line.
double? gxReplayGainDb(GxReplayGainTags tags, {required bool album}) {
  final preferred = album ? tags.albumGainDb : tags.trackGainDb;
  final other = album ? tags.trackGainDb : tags.albumGainDb;
  return preferred ?? other;
}

/// The multiplier for a gain in dB. 0 dB is 1.0, -6 dB is about 0.501.
double gxGainFactor(double db) => math.pow(10, db / 20).toDouble();
