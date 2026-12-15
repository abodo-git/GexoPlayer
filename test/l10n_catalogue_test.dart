import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/equalizer.dart';
import 'package:gexoplayer/core/state.dart' show GxThemeMode;
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/shortcuts_sheet.dart';
import 'package:gexoplayer/ui/theme.dart';

/// Every string the app shows is looked up by its English text, so a key with
/// no Arabic entry puts English on an Arabic screen, and an entry no code can
/// reach is a translation nobody can see. Neither one crashes or throws, so
/// this reads the source instead of pumping a widget.
///
/// The scan is deliberately simple: it lexes string literals and the argument
/// of every `tr()` call, and it does not follow a string through a variable. A
/// `tr()` fed by a variable therefore has to be named in [_passThroughs] with a
/// reason, and the ones whose keys come from a list get that list checked
/// against the catalogue below, so a new pass-through cannot slip in unseen.

class _Tok {
  _Tok(this.kind, this.text, this.offset, {this.value});

  /// 'id', 'str' or 'punct'.
  final String kind;
  final String text;
  final int offset;

  /// The literal's decoded value, or null when interpolation builds it.
  final String? value;
}

bool _idStart(String c) {
  final u = c.codeUnitAt(0);
  return (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || c == '_' || c == r'$';
}

bool _idPart(String c) {
  final u = c.codeUnitAt(0);
  return _idStart(c) || (u >= 48 && u <= 57);
}

bool _space(String c) =>
    c == ' ' || c == '\n' || c == '\r' || c == '\t' || c == '\f' || c == '\v';

/// Lex `s` into identifiers, one-character punctuation and string literals.
/// Comments are dropped, and the code inside `${...}` is lexed as code, so a
/// `tr()` nested in an interpolation is still seen.
List<_Tok> _lex(String s) {
  final out = <_Tok>[];
  _code(s, 0, out, untilBrace: false);
  return out;
}

int _code(String s, int i, List<_Tok> out, {required bool untilBrace}) {
  var depth = 0;
  while (i < s.length) {
    final c = s[i];
    if (c == '/' && i + 1 < s.length && s[i + 1] == '/') {
      final e = s.indexOf('\n', i);
      if (e < 0) return s.length;
      i = e;
      continue;
    }
    if (c == '/' && i + 1 < s.length && s[i + 1] == '*') {
      final e = s.indexOf('*/', i + 2);
      i = e < 0 ? s.length : e + 2;
      continue;
    }
    final rawPrefix = (c == 'r' || c == 'R') &&
        i + 1 < s.length &&
        (s[i + 1] == "'" || s[i + 1] == '"');
    if (c == "'" || c == '"' || rawPrefix) {
      final start = i;
      var raw = false;
      if (rawPrefix) {
        raw = true;
        i++;
      }
      i = _string(s, i, out, raw: raw, start: start);
      continue;
    }
    if (untilBrace) {
      if (c == '{') {
        depth++;
      } else if (c == '}') {
        if (depth == 0) return i + 1;
        depth--;
      }
    }
    if (_idStart(c)) {
      final st = i;
      while (i < s.length && _idPart(s[i])) {
        i++;
      }
      out.add(_Tok('id', s.substring(st, i), st));
      continue;
    }
    if (!_space(c)) out.add(_Tok('punct', c, i));
    i++;
  }
  return i;
}

int _string(
  String s,
  int i,
  List<_Tok> out, {
  required bool raw,
  required int start,
}) {
  final q = s[i];
  final triple = i + 2 < s.length && s[i + 1] == q && s[i + 2] == q;
  i += triple ? 3 : 1;
  final buf = StringBuffer();
  var interpolated = false;
  while (i < s.length) {
    if (triple) {
      if (s.startsWith('$q$q$q', i)) {
        i += 3;
        break;
      }
    } else {
      if (s[i] == q) {
        i++;
        break;
      }
      if (s[i] == '\n') break;
    }
    final c = s[i];
    if (!raw && c == r'\') {
      final d = i + 1 < s.length ? s[i + 1] : '';
      i += 2;
      switch (d) {
        case 'n':
          buf.write('\n');
        case 'r':
          buf.write('\r');
        case 't':
          buf.write('\t');
        case 'b':
          buf.write('\b');
        case 'f':
          buf.write('\f');
        case 'v':
          buf.write('\v');
        case 'u':
          if (i < s.length && s[i] == '{') {
            final e = s.indexOf('}', i);
            final hex = e < 0 ? '' : s.substring(i + 1, e);
            final v = int.tryParse(hex, radix: 16);
            if (v != null) buf.write(String.fromCharCode(v));
            i = e < 0 ? s.length : e + 1;
          } else if (i + 4 <= s.length) {
            final v = int.tryParse(s.substring(i, i + 4), radix: 16);
            if (v != null) buf.write(String.fromCharCode(v));
            i += 4;
          }
        case 'x':
          if (i + 2 <= s.length) {
            final v = int.tryParse(s.substring(i, i + 2), radix: 16);
            if (v != null) buf.write(String.fromCharCode(v));
            i += 2;
          }
        default:
          buf.write(d);
      }
      continue;
    }
    if (!raw && c == r'$') {
      if (i + 1 < s.length && s[i + 1] == '{') {
        interpolated = true;
        i = _code(s, i + 2, out, untilBrace: true);
        continue;
      }
      if (i + 1 < s.length && _idStart(s[i + 1])) {
        interpolated = true;
        i++;
        while (i < s.length && _idPart(s[i])) {
          i++;
        }
        continue;
      }
    }
    buf.write(c);
    i++;
  }
  out.add(
    _Tok('str', buf.toString(), start, value: interpolated ? null : '$buf'),
  );
  return i;
}

/// Literal values in a token range, joining neighbours: Dart glues `'a' 'b'`
/// into one string, and this code wraps long copy across lines that way.
List<String> _values(List<_Tok> toks, int from, int to) {
  final out = <String>[];
  StringBuffer? run;
  for (var i = from; i < to; i++) {
    final t = toks[i];
    if (t.kind == 'str') {
      if (t.value == null) {
        run = null;
        continue;
      }
      (run ??= StringBuffer()).write(t.value);
    } else if (run != null) {
      out.add(run.toString());
      run = null;
    }
  }
  if (run != null) out.add(run.toString());
  return out;
}

class _Call {
  _Call(this.file, this.line, this.arg, this.keys);
  final String file;
  final int line;
  final String arg;
  final List<String> keys;
}

/// Every `tr()` call in [src], with the literals in its argument. A call whose
/// argument carries no literal is a pass-through and comes back with no keys.
List<_Call> _trCalls(String file, String src) {
  final toks = _lex(src);
  final out = <_Call>[];
  for (var i = 0; i < toks.length; i++) {
    final t = toks[i];
    if (t.kind != 'id' || t.text != 'tr') continue;
    if (i + 1 >= toks.length) continue;
    if (toks[i + 1].kind != 'punct' || toks[i + 1].text != '(') continue;
    var depth = 0;
    var j = i + 1;
    for (; j < toks.length; j++) {
      final u = toks[j];
      if (u.kind != 'punct') continue;
      if (u.text == '(') depth++;
      if (u.text == ')') {
        depth--;
        if (depth == 0) break;
      }
    }
    if (j >= toks.length) continue;
    final arg = src.substring(toks[i + 1].offset + 1, toks[j].offset).trim();
    final line = '\n'.allMatches(src.substring(0, t.offset)).length + 1;
    out.add(_Call(file, line, arg, _values(toks, i + 2, j)));
  }
  return out;
}

/// A `tr()` fed by a variable: the literal lives somewhere the scan cannot
/// follow. Each one names where its keys come from, and the lists below are
/// checked against the catalogue, so this map is an index of the places to look
/// rather than a hole in the check.
const _passThroughs = <String, String>{
  'String en': 'the definition of tr() itself',
  'n == 1 ? enOne : enMany': 'the plural helper, picking a form by number',
  'zero': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'one': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'two': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'few': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'many': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'other': 'a plural form, passed in by trTracks / trAlbums / trResults',
  'labels[k]!': 'the tag editor\'s field labels, a map literal in the method',
  'paletteFor(m).name': 'the theme names, checked below through GxThemeMode',
  'palette.name':
      'the theme name in the header, the same names checked through GxThemeMode',
  'name': 'the equalizer preset names, checked below through GxEq.presets',
  'r[1]': 'the shortcut sheet\'s second column, checked below through rows',
  'g.name': 'a genre tag read from the file, so it falls back to the tag',
  'section[0] as String':
      'the shortcut sheet\'s section headings, checked below through sections',
};

/// A translation that is deliberately the English word. The standard's own
/// name is the same in Arabic audio software, and inventing a transliteration
/// would be a name the user does not recognise.
const _sameAsKeyOk = <String, String>{
};

void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  late final Map<String, String> sources;
  late final Map<String, List<_Tok>> lexed;
  late final List<_Call> calls;

  setUpAll(() {
    sources = {
      for (final f in files) f.path: f.readAsStringSync(),
    };
    lexed = {
      for (final e in sources.entries) e.key: _lex(e.value),
    };
    calls = [
      for (final e in sources.entries) ..._trCalls(e.key, e.value),
    ];
  });

  test('every key the code translates has an Arabic entry', () {
    final used = <String>{};
    for (final c in calls) {
      used.addAll(c.keys);
    }
    final missing = used.where((k) => !arabicKeys.contains(k)).toList()..sort();
    expect(
      missing,
      isEmpty,
      reason: 'these keys are translated but have no Arabic entry, so they '
          'render as English on an Arabic screen:\n  ${missing.join('\n  ')}',
    );
  });

  test('no Arabic entry is left that nothing can reach', () {
    final reachable = <String>{};
    for (final e in sources.entries) {
      final toks = lexed[e.key]!;
      if (e.key.endsWith('core/strings.dart')) {
        // The map itself is not evidence that a key is used; the helpers
        // above it are, and so is every tr() call in the file.
        final cut = e.value.indexOf('const _ar');
        final before = toks.where((t) => t.offset < cut).toList();
        reachable.addAll(_values(before, 0, before.length));
        continue;
      }
      reachable.addAll(_values(toks, 0, toks.length));
    }
    final dead = arabicKeys.where((k) => !reachable.contains(k)).toList()
      ..sort();
    expect(
      dead,
      isEmpty,
      reason: 'these entries translate a key that appears nowhere in lib, so '
          'they are a translation of something the app no longer says:\n  '
          '${dead.join('\n  ')}',
    );
  });

  test('every tr() call is a literal or a named pass-through', () {
    final unknown = <String>[];
    for (final c in calls) {
      if (c.keys.isNotEmpty) continue;
      if (_passThroughs.containsKey(c.arg)) continue;
      unknown.add('${c.file}:${c.line}  tr(${c.arg})');
    }
    expect(
      unknown,
      isEmpty,
      reason: 'these calls translate a value the scan cannot read, so nothing '
          'checks that its Arabic exists. Pass a literal, or name the source '
          'in _passThroughs:\n  ${unknown.join('\n  ')}',
    );
  });

  test('no entry is empty or left as its English key', () {
    final empty = <String>[];
    final english = <String>[];
    for (final e in arabicCatalogue.entries) {
      if (e.value.trim().isEmpty) {
        empty.add(e.key);
      } else if (e.value == e.key && !_sameAsKeyOk.containsKey(e.key)) {
        english.add(e.key);
      }
    }
    expect(
      empty,
      isEmpty,
      reason: 'these entries translate a key to nothing, so the line renders '
          'blank:\n  ${empty.join('\n  ')}',
    );
    expect(
      english,
      isEmpty,
      reason: 'these entries carry the English key as the Arabic, so the line '
          'renders English. Translate it, or name it in _sameAsKeyOk with the '
          'reason the English word is the right one:\n  '
          '${english.join('\n  ')}',
    );
  });

  test('the lists a pass-through reads are all translated', () {
    final missing = <String>[];
    for (final m in GxThemeMode.values) {
      final name = paletteFor(m).name;
      if (!arabicKeys.contains(name)) missing.add('theme "$name"');
    }
    for (final row in GxShortcutsSheet.rows) {
      if (!arabicKeys.contains(row[1])) missing.add('shortcut "${row[1]}"');
    }
    for (final section in GxShortcutsSheet.sections) {
      final heading = section[0] as String;
      if (!arabicKeys.contains(heading)) missing.add('section "$heading"');
    }
    for (final name in GxEq.presets.keys) {
      if (!arabicKeys.contains(name)) missing.add('preset "$name"');
    }
    // The tag editor builds this map inside its own method, so it is the one
    // list the scan cannot import.
    for (final label in const [
      'Title',
      'Artist',
      'Album',
      'Genre',
      'Year',
      'Track number',
    ]) {
      if (!arabicKeys.contains(label)) missing.add('tag "$label"');
    }
    expect(missing, isEmpty, reason: 'untranslated: ${missing.join(', ')}');
  });
}
