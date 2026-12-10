import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/track_fade.dart';

Duration ms(int v) => Duration(milliseconds: v);

void main() {
  test('no fade leaves the level alone', () {
    expect(
      trackFadeGain(fade: Duration.zero, position: ms(0), duration: ms(200000)),
      1.0,
    );
  });

  test('a track rises over the first fade and falls over the last', () {
    const fade = Duration(seconds: 4);
    const total = Duration(seconds: 200);
    expect(trackFadeGain(fade: fade, position: ms(0), duration: total), 0.0);
    expect(
      trackFadeGain(fade: fade, position: ms(1000), duration: total),
      closeTo(0.25, 1e-9),
    );
    expect(
      trackFadeGain(fade: fade, position: ms(2000), duration: total),
      closeTo(0.5, 1e-9),
    );
    expect(
      trackFadeGain(fade: fade, position: ms(100000), duration: total),
      1.0,
    );
    expect(
      trackFadeGain(fade: fade, position: ms(198000), duration: total),
      closeTo(0.5, 1e-9),
    );
    expect(
      trackFadeGain(fade: fade, position: ms(200000), duration: total),
      0.0,
    );
  });

  test('an unknown length fades in but cannot fade out', () {
    const fade = Duration(seconds: 4);
    expect(
      trackFadeGain(fade: fade, position: ms(1000), duration: Duration.zero),
      closeTo(0.25, 1e-9),
    );
    expect(
      trackFadeGain(fade: fade, position: ms(100000), duration: Duration.zero),
      1.0,
    );
  });

  test(
    'a track shorter than two fades peaks below full and never exceeds it',
    () {
      const fade = Duration(seconds: 4);
      const total = Duration(seconds: 5);
      // The two ramps meet at the middle: 2.5 / 4 = 0.625, not a crossover.
      expect(
        trackFadeGain(fade: fade, position: ms(2500), duration: total),
        closeTo(0.625, 1e-9),
      );
      var peak = 0.0;
      for (var t = 0; t <= 5000; t += 10) {
        final g = trackFadeGain(fade: fade, position: ms(t), duration: total);
        expect(g, inInclusiveRange(0.0, 1.0));
        if (g > peak) peak = g;
      }
      expect(peak, closeTo(0.625, 0.01));
    },
  );

  test('the envelope rises then falls, with no jump at the join', () {
    const fade = Duration(seconds: 4);
    const total = Duration(seconds: 20);
    var previous = 0.0;
    var turned = false;
    for (var t = 0; t <= 20000; t += 100) {
      final g = trackFadeGain(fade: fade, position: ms(t), duration: total);
      if (!turned && g < previous) turned = true;
      if (turned) {
        expect(g, lessThanOrEqualTo(previous), reason: 'fell then rose at $t');
      }
      if (!turned) {
        expect(g, greaterThanOrEqualTo(previous), reason: 'not rising at $t');
      }
      expect((g - previous).abs(), lessThan(0.03), reason: 'jump at $t');
      previous = g;
    }
    expect(turned, isTrue, reason: 'the envelope never came down');
  });

  test('a position past the end is silence, not a negative level', () {
    expect(
      trackFadeGain(
        fade: const Duration(seconds: 4),
        position: ms(250000),
        duration: ms(200000),
      ),
      0.0,
    );
  });

  test('quantising a ramp is bounded, so the engine cannot write per tick', () {
    final seen = <double>{};
    for (var t = 0; t <= 4000; t += 10) {
      seen.add(
        quantizeFadeGain(
          trackFadeGain(
            fade: const Duration(seconds: 4),
            position: ms(t),
            duration: ms(200000),
          ),
        ),
      );
    }
    expect(seen.length, lessThanOrEqualTo(65));
    expect(seen.length, greaterThan(10));
    expect(seen.contains(0.0), isTrue);
  });
}
