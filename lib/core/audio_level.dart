/// A level, as this app can honestly get one today: amplitude measured out of
/// the audio filter chain, not a spectrum.
///
/// mpv does not hand out PCM samples, so an FFT would have to invent its own
/// input - a spectrum drawn from anything but samples is a drawing, not a
/// measurement. What mpv does hand back, through the same libavfilter chain the
/// equaliser already uses, is `astats`' RMS level per frame. That is a real
/// number about the audio that is playing, and it is enough for a level meter.
/// It is not enough for a spectrum, and nothing here pretends otherwise.
library;

import 'dart:math' as math;

/// The floor of the scale, in dBFS. Everything at or below this reads as zero:
/// -60 dB is already quieter than anything anyone hears in a music track, and a
/// meter that moves at -80 dB is a meter that twitches on noise.
const gxLevelFloorDb = -60.0;

/// What mpv says when there is silence, or when the filter has not produced a
/// frame yet. Neither is a number, and neither means "zero".
const _notANumber = {'inf', '-inf', '+inf', 'nan', '-nan', 'null', ''};

/// Read one reply from the audio filter's metadata as dBFS.
///
/// mpv answers a property read with text, and the shapes it can take here are a
/// bare number (`-12.4`), a number with a unit, or one of the non-numbers above.
/// Anything that is not a number returns null - "no reading" is not "silence",
/// and a meter that treats a failed read as silence would sit at zero and look
/// like a working meter on a track that is playing.
double? parseDbfs(String? reply) {
  if (reply == null) return null;
  final t = reply.trim();
  if (_notANumber.contains(t.toLowerCase())) return null;
  // Take the first number-shaped token, so "RMS_level=-12.4" and "-12.4 dB"
  // both read, and anything with no number reads as nothing.
  final m = RegExp(r'-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?').firstMatch(t);
  if (m == null) return null;
  final v = double.tryParse(m.group(0)!);
  if (v == null || v.isNaN || v.isInfinite) return null;
  return v;
}

/// dBFS to a 0..1 bar height.
double levelFromDbfs(double dbfs) {
  if (dbfs.isNaN) return 0;
  final v = (dbfs - gxLevelFloorDb) / -gxLevelFloorDb;
  return v.clamp(0.0, 1.0).toDouble();
}

/// Turns a stream of readings into a level that can be drawn.
///
/// Two things make a meter readable rather than a seizure: it rises at once,
/// because a transient that is missed is the thing a meter is for, and it falls
/// slowly, because a bar that drops to zero between frames reads as broken. The
/// decay is per tick and the tick rate is fixed by the caller, so the meter's
/// behaviour is a property of the code and not of how often someone happens to
/// call it.
class GxLevelMeter {
  GxLevelMeter({this.decay = 0.18, this.riseRate = 1.0});

  /// How much of the gap to the target is given up per tick when falling.
  /// 0.18 at 20 ticks a second brings a full bar down in about a third of a
  /// second, which is roughly how a needle falls.
  final double decay;

  /// How much of the gap is taken up per tick when rising. 1.0 is immediate.
  final double riseRate;

  double _level = 0;

  /// The level as it should be drawn, 0..1.
  double get level => _level;

  /// Feed one reading. A null reading is a failed read, not silence: the level
  /// decays as if nothing arrived, and [lastReadFailed] says why.
  double step(double? dbfs) {
    lastReadFailed = dbfs == null;
    if (dbfs == null) {
      _level = _level * (1 - decay);
      if (_level < 0.001) _level = 0;
      return _level;
    }
    final target = levelFromDbfs(dbfs);
    final rate = target > _level ? riseRate : decay;
    _level += (target - _level) * rate;
    if (_level < 0.001) _level = 0;
    if (_level > 1) _level = 1;
    return _level;
  }

  /// True when the last reading could not be read as a number.
  bool lastReadFailed = false;

  /// The bar heights for [bands] bars at the current level, shaped so a meter
  /// looks like a meter: the outer bars move less than the middle ones, and
  /// none of them is a claim about a frequency.
  List<double> bars(int bands, {int seed = 0}) {
    if (bands <= 0) return const [];
    final out = <double>[];
    for (var i = 0; i < bands; i++) {
      // A fixed, deterministic shape - not a random walk: the same level always
      // draws the same bars, so a screenshot can be compared with the last one.
      final t = bands == 1 ? 0.0 : i / (bands - 1);
      final hump = math.sin(math.pi * t);
      final wobble = 0.5 + 0.5 * math.sin((i + seed) * 1.7);
      out.add((_level * (0.55 + 0.45 * hump) * (0.85 + 0.15 * wobble))
          .clamp(0.0, 1.0)
          .toDouble());
    }
    return out;
  }

  void reset() {
    _level = 0;
    lastReadFailed = false;
  }
}
