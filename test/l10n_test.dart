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

/// The Arabic nouns whose form the number decides. A catalogue value that
/// carries one of these beside a count is wrong for most counts.
const _countNouns = [
  'مقاطع',
  'مقطعًا',
  'مقطع',
  'نتيجة',
  'نتائج',
  'أسطر',
  'سطرًا',
  'سطر',
  'دقيقة',
  'دقائق',
];

/// The entries that carry one of those words and are right anyway, each with
/// the reason. Checked for still existing, so an exception cannot outlive the
/// string it excused.
const countNounExceptions = {
  // The singular is what this form is for: the menu hands 3 to 10 to the
  // plural string instead of this one.
  'Stop after {} min': 'the 11-and-up form, by construction',
  'Stop after {} minutes': 'the 3-to-10 form, by construction',
  // The singular branch of the search count, for 1, 11 and up, and 100+.
  '{} found': 'the singular branch of trFound',
  // "the track 3 of 12" names a position, not a number of tracks.
  'Playing {} of {}': 'a position, not a count',
  // "a new line" is part of the phrase, not the counted noun.
  '{} were not written: their names contain a line break':
      'the word is part of "a line break"',
};

/// Catalogue entries that put a count next to a noun the count decides.
List<String> countNounOffenders(Map<String, String> catalogue) {
  final offenders = <String>[];
  for (final e in catalogue.entries) {
    if (!e.key.contains('{}')) continue;
    if (countNounExceptions.containsKey(e.key)) continue;
    for (final n in _countNouns) {
      if (e.value.contains(n)) offenders.add('${e.key} -> ${e.value} ($n)');
    }
  }
  return offenders;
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
    expect(trNoneCanPlay(3),
        'لا يمكن تشغيل أي من 3 مقاطع في هذه القائمة: ملفاتها ليست في مكانها '
        'الذي تعرفه المكتبة.');
    expect(trNoneCanPlay(15),
        'لا يمكن تشغيل أي من 15 مقطعًا في هذه القائمة: ملفاتها ليست في مكانها '
        'الذي تعرفه المكتبة.');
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

  test('no sentence writes a count noun that the number decides', () {
    // Arabic inflects a noun by the number: 3 to 10 take the broken plural, 11
    // and up the singular accusative, two is a dual and zero is named. A noun
    // written into a string is therefore wrong for most counts, and that
    // mistake was found eight times in eight different sentences. Every count
    // now goes through a counter - trTracks, trAlbums, trResults, trLines,
    // trSleepDelay - and this reads the catalogue so the next sentence someone
    // writes fails here instead of on a phone.
    final offenders = countNounOffenders(arabicCatalogue);
    expect(offenders, isEmpty,
        reason: 'a count noun written into a sentence is wrong for most '
            'counts: ${offenders.join("; ")}');
    for (final key in countNounExceptions.keys) {
      expect(arabicCatalogue.containsKey(key), isTrue,
          reason: 'the exception for "$key" outlived its string');
    }
  });

  test('the count guard fails on a sentence that writes the noun', () {
    // The guard is only worth its place if it bites, so it is given a string
    // that should fail before the catalogue that should pass is trusted.
    final planted = countNounOffenders({
      'Planted {} tracks.': 'مزروع {} مقاطع.',
      'Planted nothing {}': 'لا شيء {}',
      'Planted a name {}': 'اسم {}',
    });
    expect(planted, hasLength(1), reason: planted.join('; '));
    expect(planted.single, contains('مقاطع'));
  });

  test('the library summary puts the verb before the count in Arabic', () {
    GxL10n.lang = GxLang.ar;
    expect(trScanResult(12, 3, 1, 0), 'المكتبة: أُضيف 12، حُدّث 3، حُذف 1');
    GxL10n.lang = GxLang.en;
    expect(trScanResult(12, 3, 1, 0), 'Library: 12 added, 3 updated, 1 removed');
    GxL10n.lang = GxLang.en;
  });

  test('Arabic lookup falls back to English for unknown keys', () {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    expect(tr('Queue'), 'قائمة الانتظار');
    expect(tr('a key that does not exist'), 'a key that does not exist');
  });
}
