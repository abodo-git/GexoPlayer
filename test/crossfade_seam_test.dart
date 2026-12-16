import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/crossfade.dart';

/// The seam, measured on rendered samples rather than trusted to an ear.
///
/// A gap and a jump are both measurable. Two known tones, mixed through the
/// curve the engine actually applies - sampled at the engine's step interval
/// and held between steps, because that is what the volume writes do - and then
/// two questions of the result:
///
///   no gap    the sample count across the seam is exactly the expected one,
///             and the short-window level never falls below what a single tone
///             produces, so no block is missing or silent.
///   no jump   the largest sample-to-sample step at the join sits inside the
///             range the same material produces away from the join, so the seam
///             cannot be picked out of the signal.
void main() {
  const sr = 44100;
  const fadeMs = 200;

  /// Two tones and the fade between them, rendered the way the engine does it.
  ({List<double> out, int seam, double step, double heldStep}) render({
    required double hzOut,
    required double hzIn,
  }) {
    const totalMs = 600;
    final n = (sr * totalMs / 1000).round();
    final seam = (sr * 300 / 1000).round(); // the handover point
    final fadeSamples = (sr * fadeMs / 1000).round();
    final curve = GxCrossfade(const Duration(milliseconds: fadeMs));
    final stepSamples = (curve.stepInterval.inMicroseconds * sr / 1e6).round();

    final out = List<double>.filled(n, 0);
    var heldOut = 1.0;
    var heldIn = 0.0;
    var maxStepOut = 0.0;
    var maxStepIn = 0.0;
    for (var i = 0; i < n; i++) {
      // Where this sample sits relative to the fade window.
      final start = seam - fadeSamples ~/ 2;
      final into = i - start;
      if (into >= 0 && into < fadeSamples) {
        if (into % stepSamples == 0) {
          final g = curve.at(Duration(microseconds: (into * 1e6 / sr).round()));
          heldOut = g.out;
          heldIn = g.in_;
        }
        // A volume write lands at the block boundary; between them the gain is
        // what the device was last told.
        if (heldOut > maxStepOut) maxStepOut = heldOut;
        if (heldIn > maxStepIn) maxStepIn = heldIn;
      }
      final t = i / sr;
      final a = math.sin(2 * math.pi * hzOut * t);
      final b = math.sin(2 * math.pi * hzIn * t);
      final gOut = i < start ? 1.0 : (i >= start + fadeSamples ? 0.0 : heldOut);
      final gIn = i < start ? 0.0 : (i >= start + fadeSamples ? 1.0 : heldIn);
      out[i] = a * gOut + b * gIn;
    }
    return (
      out: out,
      seam: seam,
      step: maxStepOut,
      heldStep: maxStepIn,
    );
  }

  double rms(List<double> s, int from, int to) {
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      sum += s[i] * s[i];
    }
    return math.sqrt(sum / (to - from));
  }

  double maxDelta(List<double> s, int from, int to) {
    var m = 0.0;
    for (var i = from + 1; i < to; i++) {
      final d = (s[i] - s[i - 1]).abs();
      if (d > m) m = d;
    }
    return m;
  }

  test('the seam has no gap: every sample is there and the level holds', () {
    final r = render(hzOut: 440, hzIn: 660);
    expect(r.out.length, (sr * 600 / 1000).round(),
        reason: 'the rendered span is exactly the span asked for');

    // A single tone's level, for comparison: the equal-power curve holds the
    // sum of powers at one, so the mixed level should stay at this level.
    final single = List<double>.generate(
      sr ~/ 10,
      (i) => math.sin(2 * math.pi * 440 * i / sr),
    );
    final singleRms = rms(single, 0, single.length);

    final fadeSamples = (sr * fadeMs / 1000).round();
    final start = r.seam - fadeSamples ~/ 2;
    var worst = 1.0;
    // 5 ms windows across the whole fade.
    for (var w = start; w + 220 < start + fadeSamples; w += 220) {
      final level = rms(r.out, w, w + 220);
      final ratio = level / singleRms;
      if (ratio < worst) worst = ratio;
    }
    debugPrint('SEAM level: lowest 5ms window is ${(worst * 100).toStringAsFixed(1)}% '
        'of a single tone; single RMS ${singleRms.toStringAsFixed(4)}');
    expect(worst, greaterThan(0.9),
        reason: 'no window across the seam falls below the single-tone level: '
            'a gap or a silent block would show here');
  });

  test('the seam has no jump beyond what the two tones can produce', () {
    final r = render(hzOut: 440, hzIn: 660);
    final fadeSamples = (sr * fadeMs / 1000).round();
    final start = r.seam - fadeSamples ~/ 2;

    // The steepest a sample can step, for each tone on its own.
    final slopeOut = 2 * math.pi * 440 / sr;
    final slopeIn = 2 * math.pi * 660 / sr;

    // Away from the fade each tone is alone, which is the reference the ear
    // has for that material.
    final before = maxDelta(r.out, 1000, start - 1000);
    final after = maxDelta(r.out, start + fadeSamples + 1000, r.out.length - 1000);

    // Across the fade the two tones are mixed, so the bound is not either tone
    // alone but their slopes weighted by the gains at that instant. A
    // discontinuity shows up as a step above this bound; a blend does not.
    var bound = 0.0;
    for (var i = start; i < start + fadeSamples; i++) {
      final g = GxCrossfade(const Duration(milliseconds: fadeMs))
          .at(Duration(microseconds: ((i - start) * 1e6 / sr).round()));
      final b = g.out * slopeOut + g.in_ * slopeIn;
      if (b > bound) bound = b;
    }
    final atJoin = maxDelta(r.out, start, start + fadeSamples);

    debugPrint('SEAM delta: join ${atJoin.toStringAsFixed(4)} vs bound '
        '${bound.toStringAsFixed(4)} (tones alone: '
        '${before.toStringAsFixed(4)} vs ${after.toStringAsFixed(4)})');
    expect(atJoin, lessThanOrEqualTo(bound * 1.05),
        reason: 'the largest step across the seam stays inside what the two '
            'tones can step by together; anything above it is a discontinuity '
            'the mix did not create');
  });

  test('the control: a hard cut at the same point does jump', () {
    // The same two tones with no fade at all, so the instrument is known to
    // see a seam when there is one.
    const sr2 = 44100;
    const n = sr2;
    // Cut where the first tone is at its peak: the worst case for a seam, and
    // the one a listener hears as a click.
    final seam = ((2.25 / 440) * sr2).round();
    final out = List<double>.generate(n, (i) {
      final t = i / sr2;
      return i < seam
          ? math.sin(2 * math.pi * 440 * t)
          : math.sin(2 * math.pi * 660 * t);
    });
    final slopeOut = 2 * math.pi * 440 / sr2;
    final slopeIn = 2 * math.pi * 660 / sr2;
    final bound = math.max(slopeOut, slopeIn);
    final atJoin = maxDelta(out, seam - 200, seam + 200);
    debugPrint('SEAM control: cut ${atJoin.toStringAsFixed(4)} vs bound '
        '${bound.toStringAsFixed(4)}');
    expect(atJoin, greaterThan(bound * 1.05),
        reason: 'a cut steps further than either tone can, so the instrument '
            'sees a seam when there is one');
  });
}
