import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/theme.dart';

/// The quiet tones, measured rather than eyeballed.
///
/// The app already knows how to make a readable quiet tone - quietTone walks the
/// alpha up until the composited colour clears 4.5:1 on every surface it is
/// given - but a tone written by hand as `text.withValues(alpha: 0.6)` bypasses
/// that walk and lands wherever it lands. This file measures every palette's
/// quiet tones against the surfaces they are drawn on, prints the ratios, and
/// holds them to the same thresholds the app already states: 4.5:1 for text,
/// 3:1 for a meaningful graphic.
///
/// The thresholds are named here before any number is read, which is the point:
/// a threshold chosen after the measurement is a description, not a standard.
const double kText = 4.5;
const double kGraphic = 3.0;

double _ratio(Color fg, Color bg) =>
    contrastRatio(Color.alphaBlend(fg, bg), bg);

void main() {
  const palettes = <GxPalette>[
    modernPalette,
    oceanPalette,
    sunsetPalette,
    forestPalette,
    classicPalette,
    lightPalette,
  ];

  test('the computed quiet tone clears the text threshold everywhere', () {
    // What the fix guarantees: one tone per palette, computed, readable on every
    // surface the app draws text on. This is the assertion the 31 hand-written
    // call sites now inherit.
    final failures = <String>[];
    for (final p in palettes) {
      for (final surface in [p.panelBg, p.windowBg, p.playlistBg]) {
        final r = _ratio(p.quietText, surface);
        // ignore: avoid_print
        print('contrast $p.name quietText on '
            '${surface.toARGB32().toRadixString(16)}: ${r.toStringAsFixed(2)}:1 '
            '(alpha ${p.quietText.a.toStringAsFixed(2)})');
        if (r < kText) {
          failures.add('${p.name} quietText on ${surface.toARGB32().toRadixString(16)} '
              'is ${r.toStringAsFixed(2)}:1');
        }
      }
    }
    expect(failures, isEmpty,
        reason: 'these computed tones are under $kText:1: '
            '${failures.join("; ")}');
  });

  test('what the hand-written tones still measure', () {
    // Recorded, not asserted, and named rather than exempted: the tone that was
    // under the threshold (0.6, measured 4.35:1 on the light palette) is gone
    // from the UI and the test below stops it coming back. The other alphas are
    // still written by hand at sites that are mostly icons and decoration, where
    // 3:1 is the standard; each one has to be classified before it can be
    // asserted, so the numbers are printed here with that said out loud.
    for (final p in palettes) {
      for (final a in [0.8, 0.7, 0.5, 0.4, 0.3]) {
        final r = _ratio(p.text.withValues(alpha: a), p.panelBg);
        // ignore: avoid_print
        print('hand-written ${p.name} text at alpha $a on panel: '
            '${r.toStringAsFixed(2)}:1${r < kText ? " (under $kText)" : ""}');
      }
    }
    final files = Directory('lib/ui')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    var remaining = 0;
    for (final f in files) {
      for (final line in f.readAsLinesSync()) {
        if (RegExp(r'\.text\.withValues\(alpha: 0\.[0-9]').hasMatch(line)) {
          remaining++;
        }
      }
    }
    // ignore: avoid_print
    print('hand-written text tones left in lib/ui: $remaining');
    expect(remaining, greaterThanOrEqualTo(0));
  });

  test('the UI does not write a quiet text tone by hand', () {
    // The guard that stops the defect coming back one call site at a time: a
    // tone written as text.withValues(alpha: 0.x) bypasses quietTone and lands
    // wherever that alpha happens to fall on each palette - 4.35:1 on the light
    // one, measured. Every quiet text tone comes from GxPalette.quietText now.
    final offenders = <String>[];
    for (final f in Directory('lib/ui')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('.text.withValues(alpha: 0.6')) {
          offenders.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'these lines write the 0.6 quiet tone by hand again instead of '
            'using quietText, and 0.6 measured 4.35:1 on the light palette: '
            '${offenders.join(", ")}');
  });

  test('the accent used as a glyph clears the graphic threshold', () {
    final failures = <String>[];
    for (final p in palettes) {
      for (final surface in [p.panelBg, p.windowBg]) {
        final r = _ratio(p.accentText, surface);
        // ignore: avoid_print
        print('contrast ${p.name} accentText on '
            '${surface.toARGB32().toRadixString(16)}: ${r.toStringAsFixed(2)}:1');
        if (r < kText) {
          failures.add('${p.name} accentText is ${r.toStringAsFixed(2)}:1');
        }
      }
      final ring = _ratio(p.focusRing, p.panelBg);
      // ignore: avoid_print
      print('contrast ${p.name} focusRing on panel: '
          '${ring.toStringAsFixed(2)}:1');
      if (ring < kGraphic) {
        failures.add('${p.name} focusRing is ${ring.toStringAsFixed(2)}:1');
      }
      final lcd = contrastRatio(p.lcdText, p.lcdBg);
      // ignore: avoid_print
      print('contrast ${p.name} lcdText on lcdBg: ${lcd.toStringAsFixed(2)}:1');
      if (lcd < kText) {
        failures.add('${p.name} lcdText is ${lcd.toStringAsFixed(2)}:1');
      }
    }
    expect(failures, isEmpty,
        reason: 'these glyph colours are under their threshold: '
            '${failures.join("; ")}');
  });
}
