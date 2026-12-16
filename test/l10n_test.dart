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

  test('a count inside a sentence takes the form the count takes', () {
    // "أُضيف 3 مقطعًا" was the singular accusative for a number that takes the
    // broken plural, in a sentence the person reads right after a scan.
    GxL10n.lang = GxLang.ar;
    expect(trAddedFromFolder(3), 'أُضيف 3 مقاطع من المجلد');
    expect(trAddedFromFolder(15), 'أُضيف 15 مقطعًا من المجلد');
    expect(trImported(3), 'تم استيراد 3 مقاطع');
    expect(trImported(15), 'تم استيراد 15 مقطعًا');
    GxL10n.lang = GxLang.en;
    expect(trAddedFromFolder(3), 'Added 3 tracks from folder');
    expect(trImported(3), 'Imported 3 tracks');
    GxL10n.lang = GxLang.en;
  });

  test('the save sentence counts in the form the count takes', () {
    GxL10n.lang = GxLang.ar;
    expect(trSavedPlaylist('قائمتي', 3), 'تم حفظ «قائمتي» · 3 مقاطع.');
    expect(trSavedPlaylist('قائمتي', 15), 'تم حفظ «قائمتي» · 15 مقطعًا.');
    expect(trSavedShorter('قائمتي', 2), 'تم حفظ «قائمتي»: مقطعان أقل مما كانت.');
    GxL10n.lang = GxLang.en;
    expect(trSavedPlaylist('Road Trip', 3), 'Saved «Road Trip» · 3 tracks.');
    expect(trSavedShorter('Road Trip', 2),
        'Saved «Road Trip»: 2 tracks fewer than it had.');
    GxL10n.lang = GxLang.en;
  });

  test('the sentences about unusable tracks count in the right form', () {
    GxL10n.lang = GxLang.ar;
    expect(trRemovedUnplayable(3),
        'تمت إزالة 3 مقاطع لم يكن بالإمكان تشغيلها.');
    expect(trRemovedUnplayable(15),
        'تمت إزالة 15 مقطعًا لم يكن بالإمكان تشغيلها.');
    expect(trSkippedMissing(3),
        'تم تجاوز 3 مقاطع: ملفاتها ليست في مكانها الذي تعرفه المكتبة.');
    expect(trSkippedMissing(15),
        'تم تجاوز 15 مقطعًا: ملفاتها ليست في مكانها الذي تعرفه المكتبة.');
    expect(trNotWritten(3), 'لم تُكتب 3 مقاطع: أسماؤها تحتوي على سطر جديد');
    expect(trNotWritten(15), 'لم تُكتب 15 مقطعًا: أسماؤها تحتوي على سطر جديد');
    GxL10n.lang = GxLang.en;
    expect(trRemovedUnplayable(3), 'Removed 3 tracks that could not play.');
    expect(trSkippedMissing(15),
        'Skipped 15 tracks: their files are not where the library says they are.');
    expect(trNotWritten(3),
        '3 tracks were not written: their names contain a line break');
    GxL10n.lang = GxLang.en;
  });

  test('a playlist file is counted in lines, in the form the count takes', () {
    GxL10n.lang = GxLang.ar;
    expect(trLines(3), '3 أسطر');
    expect(trLines(15), '15 سطرًا');
    expect(trLines(2), 'سطران');
    expect(trLines(1), 'سطر واحد');
    expect(trLines(0), 'لا أسطر');
    expect(trUnreadableLines(3), 'تعذّرت قراءة 3 أسطر في قائمة التشغيل هذه');
    expect(trUnreadableLines(15), 'تعذّرت قراءة 15 سطرًا في قائمة التشغيل هذه');
    GxL10n.lang = GxLang.en;
    expect(trLines(3), '3 lines');
    expect(trUnreadableLines(3),
        '3 lines in that playlist could not be read');
    GxL10n.lang = GxLang.en;
  });

  test('Arabic lookup falls back to English for unknown keys', () {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    expect(tr('Queue'), 'قائمة الانتظار');
    expect(tr('a key that does not exist'), 'a key that does not exist');
  });
}
