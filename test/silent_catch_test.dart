import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// No `catch` in lib/ swallows an error without a written decision.
///
/// On 2026-12-10 a sweep of the tree found ten catches with an empty body. Some
/// were right to be quiet, but a reader could not tell which: an empty body
/// reads the same whether the author thought about the failure or never saw it.
/// The rule that came out of that sweep is: every catch either notifies the
/// person, logs the site and what was lost, or carries a comment saying why
/// silence is right here. This test enforces the one part a machine can see -
/// a body with no statement and no comment at all is a defect, whatever it does.
///
/// What it does not check: whether the log line names the site and what was
/// lost, or whether the comment tells the truth. Those need a reader.
List<String> silentCatches(Map<String, String> files) {
  final out = <String>[];
  files.forEach((path, source) {
    final masked = _mask(source);
    for (var i = 0; i < masked.length; i++) {
      if (!masked.startsWith('catch', i)) continue;
      if (i > 0 && _isIdent(masked[i - 1])) continue;
      var j = i + 5;
      while (j < masked.length && masked[j] == ' ') {
        j++;
      }
      if (j < masked.length && masked[j] == '(') {
        final close = _matchParen(masked, j);
        if (close < 0) continue;
        j = close + 1;
      }
      while (j < masked.length && (masked[j] == ' ' || masked[j] == '\n')) {
        j++;
      }
      if (j >= masked.length || masked[j] != '{') continue;
      final end = _matchBrace(masked, j);
      if (end < 0) continue;
      final bodyMasked = masked.substring(j + 1, end);
      if (bodyMasked.trim().isNotEmpty) continue;
      final bodyReal = source.substring(j + 1, end);
      if (bodyReal.contains('//') || bodyReal.contains('/*')) continue;
      final line = '\n'.allMatches(source.substring(0, i)).length + 1;
      out.add('$path:$line');
    }
  });
  return out;
}

bool _isIdent(String c) => RegExp(r'[A-Za-z0-9_$]').hasMatch(c);

/// Replaces comments and string bodies with spaces, keeping newlines and length,
/// so brace matching cannot be fooled by a brace inside a string or a comment.
String _mask(String s) {
  final b = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
      while (i < s.length && s[i] != '\n') {
        b.write(' ');
        i++;
      }
      continue;
    }
    if (c == '/' && i + 1 < s.length && s[i + 1] == '*') {
      while (i < s.length && !(s[i] == '*' && i + 1 < s.length && s[i + 1] == '/')) {
        b.write(s[i] == '\n' ? '\n' : ' ');
        i++;
      }
      for (var k = 0; k < 2 && i < s.length; k++) {
        b.write(' ');
        i++;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      final q = c;
      b.write(q);
      i++;
      while (i < s.length) {
        if (s[i] == r'\' && i + 1 < s.length) {
          b.write('  ');
          i += 2;
          continue;
        }
        if (s[i] == q) break;
        b.write(s[i] == '\n' ? '\n' : ' ');
        i++;
      }
      if (i < s.length) {
        b.write(q);
        i++;
      }
      continue;
    }
    b.write(c);
    i++;
  }
  return b.toString();
}

int _matchParen(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == '(') depth++;
    if (s[i] == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _matchBrace(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == '{') depth++;
    if (s[i] == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

void main() {
  group('a catch with an empty body', () {
    test('is reported, with its file and line', () {
      final found = silentCatches({
        'lib/a.dart': 'void f() {\n  try {\n    g();\n  } catch (_) {}\n}\n',
      });
      expect(found, ['lib/a.dart:4']);
    });

    test('is reported when the body is only whitespace', () {
      final found = silentCatches({
        'lib/a.dart': 'void f() {\n  try {\n    g();\n'
            '  } on Object catch (e) {\n\n  }\n}\n',
      });
      expect(found, ['lib/a.dart:4']);
    });

    test('is accepted when it logs', () {
      final found = silentCatches({
        'lib/a.dart': 'void f() {\n  try {\n    g();\n'
            '  } catch (e) {\n    debugPrint("SITE lost the thing: \$e");\n  }\n}\n',
      });
      expect(found, isEmpty);
    });

    test('is accepted when a comment says why silence is right', () {
      final found = silentCatches({
        'lib/a.dart': 'void f() {\n  try {\n    g();\n'
            '  } catch (_) {\n    // Nothing is lost: the failure leaves more\n'
            '    // files on disk, never fewer.\n  }\n}\n',
      });
      expect(found, isEmpty);
    });

    test('is not invented by braces or the word catch inside strings', () {
      final found = silentCatches({
        'lib/a.dart': 'const s = "catch (_) {}";\n'
            'const t = "}";\n'
            'void f() {\n  try {\n    g();\n  } catch (e) {\n    log("\$e}");\n  }\n}\n',
      });
      expect(found, isEmpty);
    });
  });

  test('lib/ has no catch that swallows an error with nothing written', () {
    final files = <String, String>{};
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        files[e.path] = e.readAsStringSync();
      }
    }
    expect(files.length, greaterThan(20),
        reason: 'the walk found almost nothing; the path is wrong');
    expect(silentCatches(files), isEmpty,
        reason: 'each of these catches needs a log line naming the site and '
            'what was lost, or a comment saying why silence is right here');
  });
}
