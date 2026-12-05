import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';

/// Every literal key passed to tr() in the UI, so a new label cannot ship
/// untranslated without a test noticing.
Set<String> _keysInUse() {
  final keys = <String>{};
  final single = RegExp(r"""tr\(\s*'((?:[^'\\]|\\.)*)'\s*\)""");
  final double = RegExp(r'''tr\(\s*"((?:[^"\\]|\\.)*)"\s*\)''');
  final ternary = RegExp(
    r"""tr\(\s*[\w?.]+\s*\?\s*'((?:[^'\\]|\\.)*)'\s*:\s*'((?:[^'\\]|\\.)*)'\s*\)""",
  );
  for (final f
      in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
    final s = f.readAsStringSync();
    keys.addAll(single.allMatches(s).map((m) => m.group(1)!));
    keys.addAll(double.allMatches(s).map((m) => m.group(1)!));
    for (final m in ternary.allMatches(s)) {
      keys.add(m.group(1)!);
      keys.add(m.group(2)!);
    }
  }
  // The regex sees the source text; Dart would see the escaped characters.
  return keys
      .map((k) => k.replaceAll(r'\n', '\n').replaceAll(r"\'", "'"))
      .toSet();
}

void main() {
  test('every tr() label has an Arabic translation', () {
    final have = arabicKeys;
    final missing = _keysInUse().where((k) => !have.contains(k)).toList()
      ..sort();
    expect(missing, isEmpty, reason: 'untranslated: $missing');
  });

  test('Arabic lookup falls back to English for unknown keys', () {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    expect(tr('Queue'), 'قائمة الانتظار');
    expect(tr('a key that does not exist'), 'a key that does not exist');
  });
}
