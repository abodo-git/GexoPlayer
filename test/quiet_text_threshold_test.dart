import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/theme.dart';


/// Text holds 4.5:1; a graphic that carries meaning holds 3:1.
///
/// The rule was already written in theme.dart and still had holes: two places
/// drew text at a hand-picked alpha that measured under it on the light
/// palette - the queue row's number at 4.10 and the strip's artist line at
/// 3.91. Hand-picked alphas cannot be checked by reading them, so the check
/// lives here: every palette's quiet tones are measured, and the two exact
/// patterns that were under the bar cannot come back.
final allPalettes = [
  modernPalette,
  classicPalette,
  oceanPalette,
  sunsetPalette,
  forestPalette,
  lightPalette,
];

void main() {
  test('every palette\'s quiet text clears 4.5 on its own surfaces', () {
    final bad = <String>[];
    for (final p in allPalettes) {
      for (final s in [p.panelBg, p.windowBg, p.playlistBg]) {
        final tone = quietTone(p.text, [s]);
        final c = contrastRatio(Color.alphaBlend(tone, s), s);
        if (c < 4.5) bad.add('${p.name}: text on $s = ${c.toStringAsFixed(2)}');
      }
      final lcd = quietTone(p.lcdText, [p.lcdBg]);
      final lc = contrastRatio(Color.alphaBlend(lcd, p.lcdBg), p.lcdBg);
      if (lc < 4.5) bad.add('${p.name}: lcd text = ${lc.toStringAsFixed(2)}');
      final pl = quietTone(p.playlistText, [p.playlistBg]);
      final pc = contrastRatio(Color.alphaBlend(pl, p.playlistBg), p.playlistBg);
      if (pc < 4.5) bad.add('${p.name}: playlist text = ${pc.toStringAsFixed(2)}');
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('a graphic keeps its 3:1 floor, which is a different threshold', () {
    for (final p in allPalettes) {
      final g = p.quietGlyph;
      final c = contrastRatio(Color.alphaBlend(g, p.panelBg), p.panelBg);
      // 3:1 is the floor for a meaningful graphic, not a ceiling: a palette
      // whose quiet tone happens to clear more is not a defect.
      expect(c, greaterThanOrEqualTo(3.0), reason: p.name);
    }
  });

  test('no text is drawn at a hand-picked alpha that measured under the bar',
      () {
    // Both were measured on the light palette: 0.7 of lcdText on lcdBg is
    // 3.91:1, and 0.6 of playlistText on playlistBg is 4.10:1. quietTone
    // computes the alpha; these two numbers are why.
    final offenders = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      for (final line in text.split('\n')) {
        final code = line.split('//').first;
        if (code.contains('lcdText.withValues(alpha: 0.7)') ||
            code.contains('playlistText.withValues(') &&
                code.contains('alpha: 0.6')) {
          offenders.add('${f.path}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the level meter clears the graphic floor on every palette', () {
    final bad = <String>[];
    for (final p in allPalettes) {
      for (final s in [p.windowBg, p.panelBg]) {
        final tone = p.levelBar;
        final c = contrastRatio(Color.alphaBlend(tone, s), s);
        if (c < 3.0) bad.add('${p.name}: level bar on $s = ${c.toStringAsFixed(2)}');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });
}
