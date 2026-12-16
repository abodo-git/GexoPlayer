import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/crossfade.dart';

/// The curve a crossfade draws, measured rather than asserted by eye.
///
/// The audible judgement is not here: whether a crossfade sounds right is a
/// thing you listen to. What a test can hold is the shape - where each side
/// starts and ends, that neither overshoots, and that the two sides together do
/// not dip in the middle the way a linear pair does.
void main() {
  test('the outgoing side starts at full and ends at nothing', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    final start = fade.at(Duration.zero);
    final end = fade.at(const Duration(seconds: 2));
    expect(start.out, closeTo(1.0, 1e-9));
    expect(start.in_, closeTo(0.0, 1e-9));
    expect(end.out, closeTo(0.0, 1e-9));
    expect(end.in_, closeTo(1.0, 1e-9));
  });

  test('neither side overshoots past the ends of the fade', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    for (final ms in [-500, -1, 0, 500, 1000, 1999, 2000, 2001, 5000]) {
      final g = fade.at(Duration(milliseconds: ms));
      expect(g.out, inInclusiveRange(0.0, 1.0), reason: 'out at ${ms}ms');
      expect(g.in_, inInclusiveRange(0.0, 1.0), reason: 'in at ${ms}ms');
    }
  });

  test('the two sides keep their power level across the change', () {
    // Equal gain would put out + in at 1 the whole way and still dip, because
    // two tracks at half volume do not sound half as loud as one at full. The
    // power sum is what stays level.
    const fade = GxCrossfade(Duration(seconds: 2));
    for (var ms = 0; ms <= 2000; ms += 100) {
      final g = fade.at(Duration(milliseconds: ms));
      final power = g.out * g.out + g.in_ * g.in_;
      expect(power, closeTo(1.0, 1e-9), reason: 'power at ${ms}ms');
    }
  });

  test('a linear pair would dip where this one does not', () {
    // The control: at the midpoint a linear crossfade leaves each side at 0.5
    // and the pair at half the power. This curve is at 0.707 each, which is
    // the whole reason it is a cosine rather than a straight line.
    const fade = GxCrossfade(Duration(seconds: 2));
    final mid = fade.at(const Duration(seconds: 1));
    expect(mid.out, closeTo(0.7071067811865476, 1e-9));
    expect(mid.in_, closeTo(0.7071067811865476, 1e-9));
  });

  test('no fade is a cut: nothing of the old track, all of the new', () {
    const off = GxCrossfade(Duration.zero);
    expect(off.isOff, isTrue);
    final g = off.at(const Duration(milliseconds: 500));
    expect(g.out, 0.0);
    expect(g.in_, 1.0);
  });

  test('the step interval spreads the ramp rather than writing every frame', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    expect(fade.stepInterval.inMilliseconds, 50,
        reason: 'forty writes across two seconds');
    expect(const GxCrossfade(Duration.zero).stepInterval, Duration.zero);
  });
}
