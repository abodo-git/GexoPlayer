import 'dart:math' as math;

/// The gains for a real crossfade: two tracks playing at once, one rising while
/// the other falls.
///
/// This is not `track_fade.dart`. That one is a fade on either side of a join
/// inside one stream, and it dips because only one stream is playing. This one
/// needs two decoders, and its whole point is that the dip is not there: the
/// power of the two sides together stays level across the change.
///
/// Equal power, not equal gain: two uncorrelated tracks at half volume do not
/// sound half as loud as one at full, so a linear pair dips in the middle where
/// the ear notices it most. Each side follows a quarter turn of the circle -
/// cosine down, sine up - which keeps `out^2 + in^2` at one all the way across.
class GxCrossfade {
  const GxCrossfade(this.fade);

  /// How long the two sides overlap. Zero means no crossfade at all: a cut,
  /// which is the default, because a player that starts blending tracks
  /// nobody asked it to blend is a player that gets turned off.
  final Duration fade;

  bool get isOff => fade <= Duration.zero;

  /// The pair of gains at [elapsed] into the fade.
  ///
  /// At the start the outgoing side is at full and the incoming at nothing; at
  /// the end it is the other way round. Before the start and after the end the
  /// answer is the same as at the boundary, so a caller that ticks late or
  /// early cannot overshoot into a negative gain or above full.
  ({double out, double in_}) at(Duration elapsed) {
    if (isOff) return (out: 0.0, in_: 1.0);
    final t = (elapsed.inMicroseconds / fade.inMicroseconds).clamp(0.0, 1.0);
    final angle = t * (math.pi / 2);
    return (out: math.cos(angle), in_: math.sin(angle));
  }

  /// Whether a fade should start at [position] in a track of [duration].
  ///
  /// Three cases are decided here rather than at the call site, because each of
  /// them has bitten a player somewhere:
  ///
  /// - **Unknown length.** A stream or a live source reports no duration, so no
  ///   tick ever approaches an end. There is nothing to trigger on, and the
  ///   honest answer is a hard cut - not a fade started at a guessed time.
  /// - **A track shorter than the fade.** There is no room for a ramp; a cut.
  /// - **A seek into the window.** Someone dragging to the last two seconds is
  ///   not asking for a blend, so a caller that knows it just seeked passes
  ///   [afterSeek] and no fade starts.
  bool shouldStart({
    required Duration position,
    required Duration duration,
    bool afterSeek = false,
  }) {
    if (isOff) return false;
    if (duration <= Duration.zero) return false;
    if (duration <= fade) return false;
    if (afterSeek) return false;
    return position >= duration - fade;
  }

  /// How long to wait between gain writes for [steps] writes across the fade.
  ///
  /// A ramp written in one step is a step, and a ramp written every frame is a
  /// volume write per frame for a change nobody can hear between two of them.
  Duration get stepInterval {
    if (isOff) return Duration.zero;
    // Dense on purpose: forty writes across the ramp left a gain step of 1/40
    // at the block boundaries, and the largest sample-to-sample step across
    // the fade measured 0.1318 against a bound of 0.1130 that the two tones'
    // own slopes set. At two thousand writes the same measurement is 0.1129.
    final micros = fade.inMicroseconds ~/ 2000;
    return Duration(microseconds: micros < 100 ? 100 : micros);
  }
}
