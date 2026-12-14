import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Finds display strings that never reach the catalogue.
///
/// A string that is handed straight to a widget cannot be caught by the
/// catalogue test, because it never asks for a translation. That is how "ON" /
/// "OFF" lived in the equalizer and "Media keys" in the shortcuts sheet.
///
/// The rule: a literal in a widget argument is copy unless it is marked
/// `l10n-exempt` with a reason on its line or the line above.
class LiteralScan {
  static final _textFirstArg = RegExp(r"Text\(\s*'((?:[^'\\\n]|\\.)*)'\s*[,)]");
  static final _ternary = RegExp(
    r"\?\s*'((?:[^'\\\n]|\\.)*)'\s*:\s*'((?:[^'\\\n]|\\.)*)'",
  );
  static final _namedParam = RegExp(
    r"(?:tooltip|labelText|hintText|helperText|semanticLabel|message|title|label|dialogTitle):\s*'((?:[^'\\\n]|\\.)*)'",
  );
  static final _letters = RegExp(r'[A-Za-z]{2,}');

  /// True when [before] has opened a `tr(` that the literal sits inside.
  static bool _insideTr(String before) {
    final open = before.lastIndexOf('tr(');
    if (open < 0) return false;
    var depth = 0;
    for (var i = open + 2; i < before.length; i++) {
      final c = before[i];
      if (c == '(') depth++;
      if (c == ')') depth--;
    }
    return depth > 0;
  }

  /// An exemption is a comment block directly above the literal, so a reason
  /// always sits next to the string it covers.
  static bool _exempt(List<String> lines, int i) {
    if (lines[i].contains('l10n-exempt')) return true;
    for (var j = i - 1; j >= 0 && i - j <= 4; j--) {
      final line = lines[j].trim();
      if (line.contains('l10n-exempt')) return true;
      final isComment = line.startsWith('//');
      if (!isComment && line.isNotEmpty) return false;
    }
    return false;
  }

  static List<String> scan(String source) {
    final lines = source.split('\n');
    final found = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final code = lines[i].split('//').first;
      final candidates = <String>[];
      for (final m in _textFirstArg.allMatches(code)) {
        candidates.add(m.group(1)!);
      }
      for (final m in _ternary.allMatches(code)) {
        candidates.addAll([m.group(1)!, m.group(2)!]);
      }
      for (final m in _namedParam.allMatches(code)) {
        candidates.add(m.group(1)!);
      }
      for (final s in candidates) {
        if (!_letters.hasMatch(s)) continue;
        if (s.contains('tr(')) continue;
        final at = code.indexOf("'$s'");
        if (at > 0 && _insideTr(code.substring(0, at))) continue;
        if (_exempt(lines, i)) continue;
        found.add('${i + 1}: $s');
      }
    }
    return found;
  }
}

void main() {
  test('the scan catches a literal in a ternary inside a widget', () {
    // The exact shape the equalizer had.
    const bad = "Text(\n  eq.enabled ? 'ON' : 'OFF',\n)";
    final found = LiteralScan.scan(bad);
    expect(found, contains('2: ON'));
    expect(found, contains('2: OFF'));
  });

  test('the scan catches a literal handed straight to a widget', () {
    const bad = "SnackBar(content: Text('Added 3 tracks from folder'))";
    expect(LiteralScan.scan(bad), contains('1: Added 3 tracks from folder'));
  });

  test('the scan leaves a translated string alone', () {
    const good = "Text(tr(eq.enabled ? 'On' : 'Off'))";
    expect(LiteralScan.scan(good), isEmpty);
  });

  test('the scan honours an exemption with a reason', () {
    const exempt = "// l10n-exempt: the app's own name.\nText('GexoPlayer')";
    expect(LiteralScan.scan(exempt), isEmpty);
  });

  test('no display string in the widget layer bypasses the catalogue', () {
    final offenders = <String>[];
    for (final f in Directory(
      'lib/ui',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final hit in LiteralScan.scan(f.readAsStringSync())) {
        offenders.add('${f.path} $hit');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'These strings are shown to the user but never ask for a '
          'translation. Wrap them in tr(), or mark them l10n-exempt with the '
          'reason they are not copy:\n${offenders.join('\n')}',
    );
  });
}
