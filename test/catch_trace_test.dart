import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A catch that throws the error away leaves a trace, or says why it need not.
///
/// The rule came out of two live defects in one day: the lyrics read returned
/// null for "no file", "empty file" and "could not read", and the media session
/// caught its own failure and returned null, so a run with no notification, no
/// lock screen and no headset buttons left nothing anywhere to read. Both were
/// catches whose body was a single `return`, which the earlier
/// `silent_catch_test` cannot see: that one only flags a body with no statement
/// at all, and a `return null;` is a statement.
///
/// So this test asks a narrower question than "is this catch right". A catch
/// that discards the error - its whole body is a return, a continue or a break
/// - must either write the error to the log or carry a reason next to it saying
/// why the error carries no information. A catch that keeps something (sets a
/// damage flag, folds the error into a result the screen shows) is not asked
/// for a log line: it already kept something, and only a reader can judge
/// whether it kept enough.
///
/// What it does not check: whether the log line names the site and what was
/// lost, and whether the written reason is true. Those need a reader. It also
/// cannot see a catch that keeps the error in a variable nobody reads - that is
/// the shape of a lie this check is blind to on purpose, because telling it
/// from a real use needs types, not text.
const String marker = 'error carries nothing:';

/// Catches in [files] whose body only returns/continues/breaks and that leave
/// no trace: no `GxAppLog.write`, no marker with a reason of five words or more.
List<String> untracedCatches(Map<String, String> files) {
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
      final bodyReal = source.substring(j + 1, end);
      final stmts = bodyMasked
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (stmts.isEmpty) continue; // silent_catch_test owns the empty body.
      final discards = stmts.every(
        (l) => RegExp(r'^(return|continue|break)\b').hasMatch(l),
      );
      if (!discards) continue;
      if (bodyMasked.contains('GxAppLog.write(')) continue;
      if (_reasonWords(bodyReal) >= 5) continue;
      final line = '\n'.allMatches(source.substring(0, i)).length + 1;
      out.add('$path:$line');
    }
  });
  return out;
}

/// How many words of reason follow the marker inside [body], 0 when absent.
int _reasonWords(String body) {
  final at = body.indexOf(marker);
  if (at < 0) return 0;
  var rest = body.substring(at + marker.length);
  final nextCatch = rest.indexOf('catch');
  if (nextCatch >= 0) rest = rest.substring(0, nextCatch);
  // Only the comment run counts: the first line of code after it is the catch's
  // own body, and its words are not a reason ("return null" would otherwise be
  // enough to pass a marker with nothing after it).
  final kept = <String>[];
  final lines = rest.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].trim();
    // The first line is the rest of the marker's own comment line, so it is
    // kept whatever it starts with; after that only comment lines continue it.
    if (i == 0 ||
        t.isEmpty ||
        t.startsWith('//') ||
        t.startsWith('*') ||
        t.startsWith('/*')) {
      kept.add(lines[i]);
      continue;
    }
    break;
  }
  final words = kept
      .join(' ')
      .replaceAll('//', ' ')
      .replaceAll('/*', ' ')
      .replaceAll('*/', ' ')
      .split(RegExp(r'[^A-Za-z0-9_]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  return words.length;
}

bool _isIdent(String c) => RegExp(r'[A-Za-z0-9_$]').hasMatch(c);

int _matchParen(String s, int open) {
  var d = 0;
  for (var k = open; k < s.length; k++) {
    if (s[k] == '(') d++;
    if (s[k] == ')') {
      d--;
      if (d == 0) return k;
    }
  }
  return -1;
}

int _matchBrace(String s, int open) {
  var d = 0;
  for (var k = open; k < s.length; k++) {
    if (s[k] == '{') d++;
    if (s[k] == '}') {
      d--;
      if (d == 0) return k;
    }
  }
  return -1;
}

/// Blanks comments and string bodies, keeping length and newlines, so brace
/// matching cannot be fooled by a brace inside a string or a comment.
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
      while (i < s.length &&
          !(s[i] == '*' && i + 1 < s.length && s[i + 1] == '/')) {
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
        b.write(s[i]);
        if (s[i] == q) {
          i++;
          break;
        }
        i++;
      }
      continue;
    }
    b.write(c);
    i++;
  }
  return b.toString();
}

Map<String, String> _libFiles() {
  final out = <String, String>{};
  for (final e in Directory('lib').listSync(recursive: true)) {
    if (e is! File || !e.path.endsWith('.dart')) continue;
    out[e.path] = e.readAsStringSync();
  }
  return out;
}

void main() {
  test('a bare return in a catch is a discarded error', () {
    final files = {
      'lib/x.dart': 'void f() {\n  try {\n    g();\n  } catch (_) {\n'
          '    return null;\n  }\n}\n',
    };
    expect(untracedCatches(files), ['lib/x.dart:4']);
  });

  test('a catch that logs is left alone', () {
    final files = {
      'lib/x.dart': 'void f() {\n  try {\n    g();\n  } catch (e) {\n'
          '    unawaited(GxAppLog.write(\'SITE failed: \$e\'));\n'
          '    return null;\n  }\n}\n',
    };
    expect(untracedCatches(files), isEmpty);
  });

  test('a marked reason with words is accepted, a stub is not', () {
    final withReason = {
      'lib/x.dart': 'void f() {\n  try {\n    g();\n  } catch (_) {\n'
          '    // error carries nothing: the bytes are not an image the decoder\n'
          '    // can read and the caller already treats that as no accent.\n'
          '    return null;\n  }\n}\n',
    };
    final stub = {
      'lib/x.dart': 'void f() {\n  try {\n    g();\n  } catch (_) {\n'
          '    // error carries nothing: safe to ignore.\n'
          '    return null;\n  }\n}\n',
    };
    expect(untracedCatches(withReason), isEmpty);
    expect(untracedCatches(stub), ['lib/x.dart:4'],
        reason: 'a reason has to say why the error carries nothing, and '
            '"safe to ignore" is the phrase the rule exists to reject');
  });

  test('a catch that keeps something is not asked for a log line', () {
    final files = {
      'lib/x.dart': 'void f() {\n  try {\n    g();\n  } catch (_) {\n'
          '    _damaged = true;\n    return null;\n  }\n}\n',
    };
    expect(untracedCatches(files), isEmpty);
  });

  test('lib/ has no catch that discards an error without a trace', () {
    final files = _libFiles();
    final bad = untracedCatches(files);
    expect(files.length, greaterThan(30));
    expect(bad, isEmpty,
        reason: 'these catches throw the error away and leave nothing behind; '
            'log it, or write why it carries nothing: ${bad.join(", ")}');
    final marked = files.values
        .where((s) => s.contains(marker))
        .length;
    // ignore: avoid_print
    print('CATCHES marked "error carries nothing": $marked files');
  });
}
