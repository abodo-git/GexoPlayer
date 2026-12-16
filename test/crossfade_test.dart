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

  test('a fade starts inside the last window of a known length', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    bool start(int ms, {int durMs = 10000, bool afterSeek = false}) =>
        fade.shouldStart(
          position: Duration(milliseconds: ms),
          duration: Duration(milliseconds: durMs),
          afterSeek: afterSeek,
        );
    expect(start(7000), isFalse, reason: 'three seconds left is too early');
    expect(start(8000), isTrue, reason: 'the window opens at the fade length');
    expect(start(9999), isTrue);
  });

  test('an unknown length is a cut, not a fade at a guessed time', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    expect(
      fade.shouldStart(
        position: const Duration(minutes: 5),
        duration: Duration.zero,
      ),
      isFalse,
      reason: 'a stream reports no length, so no tick approaches an end',
    );
  });

  test('a track shorter than the fade is a cut', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    expect(
      fade.shouldStart(
        position: const Duration(milliseconds: 900),
        duration: const Duration(seconds: 1),
      ),
      isFalse,
    );
  });

  test('a seek into the window does not start a fade', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    expect(
      fade.shouldStart(
        position: const Duration(milliseconds: 8500),
        duration: const Duration(seconds: 10),
        afterSeek: true,
      ),
      isFalse,
      reason: 'dragging to the end is not a request to blend',
    );
  });

  test('a fade that is off never starts, whatever the position', () {
    const off = GxCrossfade(Duration.zero);
    expect(
      off.shouldStart(
        position: const Duration(seconds: 9),
        duration: const Duration(seconds: 10),
      ),
      isFalse,
    );
  });

  test('the step interval spreads the ramp rather than writing every frame', () {
    const fade = GxCrossfade(Duration(seconds: 2));
    expect(fade.stepInterval, const Duration(milliseconds: 1),
        reason: 'two thousand writes across two seconds, because forty left a '
            'gain step at each block boundary that showed up in the signal');
    expect(const GxCrossfade(Duration(milliseconds: 100)).stepInterval,
        const Duration(microseconds: 100),
        reason: 'a short fade keeps the floor rather than writing every sample');
    expect(const GxCrossfade(Duration.zero).stepInterval, Duration.zero);
  });
}
