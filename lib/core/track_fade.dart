/// The volume envelope for a track fade.
///
/// A track comes up over its first [fade] and goes down over its last [fade].
/// This is not a crossfade: a crossfade plays two tracks at once, one rising
/// while the other falls, and one stream cannot do that. What one stream can
/// do is this, and the name says which one it is.
///
/// The join itself is not touched by any of it. The next file is still opened
/// in the completion callback with the gapless options the engine already sets,
/// so the fade cannot lengthen the gap between tracks; what it changes is the
/// level on either side of the join, which reaches zero exactly at it. The cost
/// of turning it on is that dip, and that is the honest price of a fade without
/// a second decoder.
library;

/// The gain (0..1) for [position] inside a track of [duration].
///
/// [duration] may be unknown - zero - and then there is no fade out, because
/// nothing knows where the end is; the fade in still applies, since it only
/// needs the position. A track shorter than two fades peaks below full volume
/// rather than crossing over, which is what the smaller of the two ramps does
/// on its own.
double trackFadeGain({
  required Duration fade,
  required Duration position,
  required Duration duration,
}) {
  if (fade <= Duration.zero) return 1.0;
  final p = position.inMicroseconds;
  final f = fade.inMicroseconds;
  final rising = p <= 0 ? 0.0 : (p >= f ? 1.0 : p / f);
  if (duration <= Duration.zero) return rising;
  final left = duration.inMicroseconds - p;
  final falling = left <= 0 ? 0.0 : (left >= f ? 1.0 : left / f);
  return rising < falling ? rising : falling;
}

/// [gain] rounded to one of [fadeSteps] levels.
///
/// The engine applies a volume only when this changes, which is what keeps a
/// fade from becoming a volume write per position tick: a ramp is 64 writes at
/// most, and 64 steps over a few seconds is a smooth level change, not a stair.
double quantizeFadeGain(double gain, {int fadeSteps = 64}) {
  if (gain <= 0) return 0.0;
  if (gain >= 1) return 1.0;
  return (gain * fadeSteps).roundToDouble() / fadeSteps;
}
