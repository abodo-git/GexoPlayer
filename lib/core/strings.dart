/// UI language. Strings are looked up by their English text, so a missing
/// translation falls back to English instead of showing a key.
enum GxLang { en, ar }

class GxL10n {
  static GxLang lang = GxLang.en;
  static bool get rtl => lang == GxLang.ar;
}

/// Every key that has an Arabic translation. Tests use this to catch gaps.
Set<String> get arabicKeys => _ar.keys.toSet();

/// The catalogue itself, for the test that reads what each entry says rather
/// than only whether it exists. Nothing in the app reads this.
Map<String, String> get arabicCatalogue => _ar;

String tr(String en) => GxL10n.lang == GxLang.ar ? (_ar[en] ?? en) : en;

/// "Adding to "Morning"" - the chip that names where a selection will go.
///
/// The quote pair lives in the translated string, not in the widget: Arabic
/// sets it as «», English as "", and each locale has to be able to change it
/// without touching layout code.
String trAddingTo(String name) => tr('Adding to "{}"').replaceFirst('{}', name);

/// "3 found" / "النتائج: 3" - the count in a search field. Each locale puts
/// the number where it belongs rather than following English's order.
/// Arabic inflects the count, so the noun is chosen by the number: 3 to 10
/// take the broken plural, 11 and up the singular. A single fixed "نتيجة" said
/// "3 نتيجة" for three results, which is the same mistake the sleep menu made
/// with its minutes.
String trFound(int n) {
  if (!GxL10n.rtl) return tr('{} found').replaceFirst('{}', '$n');
  if (n == 0) return tr('No results');
  if (n == 2) return tr('Two results');
  final r = n % 100;
  if (r >= 3 && r <= 10) return '$n ${tr('results')}';
  return '$n ${tr('result')}';
}

/// "Playing 3 of 12" - where you are in the queue. The verb is there because
/// a bare "3 of 12" reads equally well as a page number. Each locale orders the
/// two numbers itself rather than following English's.
String trOfTotal(int at, int total) =>
    tr('Playing {} of {}')
        .replaceFirst('{}', '$at')
        .replaceFirst('{}', '$total');

/// The result of scanning a folder into the library, in one line.
String trScanResult(int added, int updated, int removed, int failed) {
  var line = tr('Library: {} added, {} updated, {} removed')
      .replaceFirst('{}', '$added')
      .replaceFirst('{}', '$updated')
      .replaceFirst('{}', '$removed');
  if (failed > 0) {
    line += tr(', {} with no tags').replaceFirst('{}', '$failed');
  }
  return line;
}

/// The name in a path, without importing path: one sentence, one split.
String _scanFileName(String path) {
  final cut = path.lastIndexOf(RegExp(r'[/\\]'));
  return cut < 0 ? path : path.substring(cut + 1);
}

/// What a scan says about files whose tags could not be read at all.
///
/// A count is not enough: the person needs to know which files, because the
/// answer for each is that it is listed under its file name and has to be
/// tagged again. A file that carries no tags is a different answer and is
/// counted in the summary instead.
String trScanUnreadable(List<String> paths) {
  if (paths.isEmpty) return '';
  final names = paths.take(3).map(_scanFileName).join(trListSeparator);
  final more = paths.length - 3;
  final tail = more > 0
      ? tr(', and {} more').replaceFirst('{}', '$more')
      : '';
  if (paths.length == 1) {
    return tr(
      'This file could not be read at all, so it is listed under its file '
      'name: {}',
    ).replaceFirst('{}', names);
  }
  return tr(
    '{} files could not be read at all, so they are listed under their file '
    'names: {}',
  ).replaceFirst('{}', '${paths.length}').replaceFirst('{}', names + tail);
}

/// What a scan reports, in one line, from what it found.
///
/// The three outcomes are told apart by their words, because they are three
/// different things: a folder that is not there any more removed rows and kept
/// their marks, a folder that could not be listed removed nothing, and a scan
/// that worked reports counts. Files whose tags could not be read are named
/// after the counts; files that carry no tags are counted in them.
String trScanReport({
  required int added,
  required int updated,
  required int removed,
  required int failed,
  required List<String> unreadable,
  required bool rootGone,
  required int found,
  String? error,
}) {
  if (error != null) {
    // A half-read folder is not a failure: say what was indexed from what could
    // be read, so the person is not told "nothing" about files the app saw.
    final indexed = added + updated;
    if (indexed == 0) {
      return tr('Could not read that folder. Check that the app is allowed to '
          'open it; nothing was removed.');
    }
    return tr(
      'Could not read all of that folder. {} were indexed from what could be '
      'read, and nothing was removed.',
    ).replaceFirst('{}', trTracks(indexed));
  }
  if (rootGone) return trScanGone(removed);
  // Zero counts are two different answers: a folder with no music in it, and a
  // folder whose music is all in the library already. "0 added, 0 updated, 0
  // removed" says neither.
  if (found == 0) return tr('That folder has no music in it.');
  if (added == 0 && updated == 0 && removed == 0) {
    return tr('Nothing changed: everything in that folder is already in your '
        'library.');
  }
  final counts = trScanResult(added, updated, removed, failed);
  final named = trScanUnreadable(unreadable);
  return named.isEmpty ? counts : '$counts. $named';
}

/// What a scan of a folder that is not there any more says.
///
/// A missing root removes its rows - that is the recorded decision, and the
/// marks are path-keyed so they come back with the folder - but "40 removed"
/// on its own reads as something the person did. The sentence says which of
/// the two happened, and says where the marks went.
String trScanGone(int removed) {
  if (removed == 0) return tr('That folder is not there any more.');
  return tr(
    'That folder is not there any more. {} were removed from the library; '
    'their marks are kept and they come back with it.',
  ).replaceFirst('{}', trTracks(removed));
}

/// Arabic counts inflect four ways and the number is part of the phrasing:
/// zero is named, two is a dual, three to ten take the broken plural, and
/// eleven and up take the singular accusative. Hundreds follow their last two
/// digits, so 100 is singular and 103 is plural. English keeps its two forms.
/// The count follows the language, not the other way round.
String _count(
  int n, {
  required String enOne,
  required String enMany,
  required String zero,
  required String one,
  required String two,
  required String few,
  required String many,
  required String other,
}) {
  if (!GxL10n.rtl) return '$n ${tr(n == 1 ? enOne : enMany)}';
  final r = n % 100;
  if (n == 0) return tr(zero);
  if (n == 1) return tr(one);
  if (n == 2) return tr(two);
  if (r >= 3 && r <= 10) return '$n ${tr(few)}';
  if (r >= 11 && r <= 99) return '$n ${tr(many)}';
  return '$n ${tr(other)}';
}

/// The sleep timer offers presets from 5 to 90 minutes. Arabic uses the
/// plural for 5 and 10 and the singular for the other presets.
String trSleepDelay(int minutes) {
  if (GxL10n.rtl && minutes >= 3 && minutes <= 10) {
    return tr('Stop after {} minutes').replaceFirst('{}', '$minutes');
  }
  return tr('Stop after {} min').replaceFirst('{}', '$minutes');
}

/// The three sentences that report tracks the app could not use, each with the
/// count in the form the count takes: "3 مقاطع" and "15 مقطعًا".
String trNoneCanPlay(int n) => tr(
      'None of the {} in this queue can play: their files are not where the '
      'library says they are.',
    ).replaceFirst('{}', trTracks(n));

String trSkippedMissing(int n) => tr(
      'Skipped {}: their files are not where the library says they are.',
    ).replaceFirst('{}', trTracks(n));

String trRemovedUnplayable(int n) =>
    tr('Removed {} that could not play.').replaceFirst('{}', trTracks(n));

/// The lines a playlist file carried that could not be read, in the form the
/// count takes.
String trUnreadableLines(int n) =>
    tr('{} in that playlist could not be read').replaceFirst('{}', trLines(n));

String trNotWritten(int n) => tr(
      '{} were not written: their names contain a line break',
    ).replaceFirst('{}', trTracks(n));

/// What saving a playlist says it did, with the count in the form the count
/// takes: "3 مقاطع" and "15 مقطعًا", not one fixed word for both.
String trSavedPlaylist(String name, int tracks) =>
    tr('Saved «{}» · {}.').replaceFirst('{}', name).replaceFirst(
      '{}',
      trTracks(tracks),
    );

/// The same sentence when the save left the list shorter than it was.
String trSavedShorter(String name, int fewer) =>
    tr('Saved «{}»: {} fewer than it had.').replaceFirst('{}', name).replaceFirst(
      '{}',
      trTracks(fewer),
    );

/// What a folder scan says it added: the count in the sentence, in the form
/// the count takes. "أُضيف 3 مقطعًا" was the singular for a number that takes
/// the plural, and the fix is the same one the counts already use.
String trAddedFromFolder(int n) =>
    tr('Added {} from folder').replaceFirst('{}', trTracks(n));

/// What importing a playlist file says it added, by the same rule.
String trImported(int n) => tr('Imported {}').replaceFirst('{}', trTracks(n));

/// "1 track" / "مقطعان"
String trTracks(int n) => _count(
  n,
  enOne: 'track',
  enMany: 'tracks',
  zero: 'No tracks',
  one: 'One track',
  two: 'Two tracks',
  few: 'tracks',
  many: 'track (eleven or more)',
  other: 'track',
);

/// "2 albums" / "ألبومان", by the same rules.
String trAlbums(int n) => _count(
  n,
  enOne: 'album',
  enMany: 'albums',
  zero: 'No albums',
  one: 'One album',
  two: 'Two albums',
  few: 'albums',
  many: 'album (eleven or more)',
  other: 'album',
);

/// "3 lines" / "3 أسطر", by the same rules. A playlist file is counted in
/// lines, not tracks, and Arabic inflects this noun differently from tracks.
String trLines(int n) => _count(
  n,
  enOne: 'line',
  enMany: 'lines',
  zero: 'No lines',
  one: 'One line',
  two: 'Two lines',
  few: 'lines',
  many: 'line (eleven or more)',
  other: 'line',
);

/// "3 results" / "3 نتائج", by the same rules.
String trResults(int n) => _count(
  n,
  enOne: 'result',
  enMany: 'results',
  zero: 'No results',
  one: 'One result',
  two: 'Two results',
  few: 'results',
  many: 'result (eleven or more)',
  other: 'result',
);

/// The list separator is part of the language too: Arabic sets a ،
String get trListSeparator => GxL10n.rtl ? '، ' : ', ';

/// "2 tracks removed" - the batch undo toast after a playlist edit session.
String trRemoved(int n) =>
    '$n ${tr(n == 1 ? 'track removed' : 'tracks removed')}';

const _ar = <String, String>{
  'Library': 'المكتبة',
  'Add to playlist': 'إضافة إلى قائمة',
  'Already in': 'موجود بالفعل في',
  'Close': 'إغلاق',
  'Could not read that playlist file': 'تعذر قراءة ملف القائمة',
  'Could not save the playlist': 'تعذر حفظ القائمة',
  'Could not scan that folder': 'تعذر فحص هذا المجلد',
  'Could not read all of that folder. {} were indexed from what could be '
          'read, and nothing was removed.':
      'تعذرت قراءة المجلد كله. فُهرس {} مما أمكن قراءته، ولم يُحذف شيء.',
  'That folder cannot be opened from here. Choose one on this device.':
      'لا يمكن فتح هذا المجلد من هنا. اختر مجلدًا على هذا الجهاز.',
  'Could not read that folder. Check that the app is allowed to open it; '
          'nothing was removed.':
      'تعذرت قراءة هذا المجلد. تحقق من أن التطبيق مسموح له بفتحه، ولم يُحذف شيء.',
  'That folder is not there any more.': 'هذا المجلد لم يعد موجودًا.',
  'That folder has no music in it.': 'لا توجد موسيقى في هذا المجلد.',
  'No albums yet.': 'لا توجد ألبومات بعد.',
  'No artists yet.': 'لا يوجد فنانون بعد.',
  'No genres yet.': 'لا توجد أنواع بعد.',
  'No folders yet.': 'لا توجد مجلدات بعد.',
  'A folder of audio files is what fills this.':
      'مجلد من الملفات الصوتية هو ما يملأ هذا.',
  'Genres come from the tags of the files you add.':
      'الأنواع تأتي من وسوم الملفات التي تضيفها.',
  'Scan a folder and it is listed here.': 'افحص مجلدًا وسيظهر هنا.',
  'Replace the queue you have now?': 'أتريد استبدال قائمة التشغيل الحالية؟',
  'The saved file has a different queue. Loading it replaces the one on screen, '
      'and this session\'s queue is not saved anywhere else.':
      'الملف المحفوظ يحتوي على قائمة تشغيل مختلفة. تحميله يستبدل القائمة المعروضة، وقائمة هذه الجلسة غير محفوظة في مكان آخر.',
  'Keep mine': 'أبقِ قائمتي',
  'Replace it': 'استبدلها',
  'Kept the queue you have now.': 'تم الاحتفاظ بقائمة التشغيل الحالية.',
  'Still could not read it. The copy that was kept is still there.':
      'تعذّرت قراءته مرة أخرى. النسخة التي تم الاحتفاظ بها ما زالت موجودة.',
  'Nothing changed: everything in that folder is already in your library.':
      'لم يتغيّر شيء: كل ما في هذا المجلد موجود في مكتبتك بالفعل.',
  'Skipped {}: their files are not where the library says they are.':
      'تم تجاوز {}: ملفاتها ليست في مكانها الذي تعرفه المكتبة.',
  '(folder missing)': '(المجلد غير موجود)',
  'None of these files can play': 'لا يمكن تشغيل أي من هذه الملفات',
  'Remove them': 'أزلها',
  'Open the library': 'افتح المكتبة',
  'Saved «{}» · {}.': 'تم حفظ «{}» · {}.',
  'Saved «{}»: {} fewer than it had.': 'تم حفظ «{}»: {} أقل مما كانت.',
  'Removed {} that could not play.':
      'تمت إزالة {} لم يكن بالإمكان تشغيلها.',
  'None of the {} in this queue can play: their files are not where the '
          'library says they are.':
      'لا يمكن تشغيل أي من {} في هذه القائمة: ملفاتها ليست في مكانها الذي تعرفه المكتبة.',
  'Skipped «{}»: the file is not where the library says it is.':
      'تم تجاوز «{}»: الملف ليس في مكانه الذي تعرفه المكتبة.',
  'This file could not be read at all, so it is listed under its file name: {}':
      'تعذّرت قراءة هذا الملف كليًا، لذلك يظهر باسم ملفه: {}',
  '{} files could not be read at all, so they are listed under their file '
      'names: {}': 'تعذّرت قراءة {} ملفات كليًا، لذلك تظهر بأسماء ملفاتها: {}',
  ', and {} more': '، و{} غيرها',
  'That folder is not there any more. {} were removed from the library; '
      'their marks are kept and they come back with it.':
      'هذا المجلد لم يعد موجودًا. تمت إزالة {} من المكتبة؛ العلامات محفوظة وتعود معه.',
  'Edit tracks': 'تعديل المقطوعات',
  'No audio files found in that folder': 'لا توجد ملفات صوتية في هذا المجلد',
  'PRE': 'مسبق',
  'Remove from playlist': 'إزالة من القائمة',
  'Search': 'بحث',
  'Song actions': 'خيارات المقطع',
  'That playlist file is empty': 'ملف القائمة فارغ',
  'Undo remove': 'تراجع عن الإزالة',
  'added to': 'أضيفت إلى',
  'Adding to "{}"': 'الإضافة إلى «{}»',
  'More tabs': 'مزيد من التبويبات',
  'Tags reset to the file': 'أُعيدت الوسوم إلى الملف',
  'Could not save the tags': 'تعذّر حفظ الوسوم',
  'the saved edits could not be read, so they were not overwritten':
      'تعذّرت قراءة الوسوم المحفوظة، فلم تُستبدل',
  'Playlist reordered': 'أُعيد ترتيب قائمة التشغيل',
  'Find in this playlist': 'ابحث في قائمة التشغيل',
  'of': 'من',
  'Remove from library': 'إزالة من المكتبة',
  'Removed from the library': 'أُزيلت من المكتبة',
  'The track leaves the library, but a playlist that contains it keeps the '
          'row and shows it as missing. The file stays on disk. You can undo '
          'this.':
      'يُزال المقطع من المكتبة، لكن قوائم التشغيل التي تحتويه تبقى محفوظة '
      'وتُظهره كمفقود. الملف يبقى على القرص. يمكن التراجع عن ذلك.',
  'Deleting a playlist removes the list, not the tracks or the files.':
      'حذف القائمة يزيل القائمة نفسها، لا المقطوعات ولا الملفات.',
  'No favorites yet.': 'المفضلة فارغة',
  'Nothing played yet.': 'لم يُشغَّل شيء بعد',
  'In the queue': 'في قائمة الانتظار',
  'In the playlist editor': 'في محرر قائمة التشغيل',
  'Move that track': 'لتحريك المقطع',
  'Remove that track': 'لإزالة المقطع',
  'Ctrl + \u2191\u2193 move \u00b7 Delete removes':
      'Ctrl + \u2191\u2193 للتحريك \u00b7 Delete للحذف',
  'all missing': 'كلها مفقودة',
  'None of these tracks can be found': 'لا يمكن العثور على أي من هذه المقطوعات',
  'Delete playlist': 'حذف القائمة',
  'Add from the library': 'إضافة من المكتبة',
  'Menu': 'القائمة',
  'Library is empty.': 'المكتبة فارغة.',
  'Nothing queued yet.': 'لا شيء في قائمة الانتظار بعد.',
  'Nothing playing': 'لا شيء قيد التشغيل',
  'Skipped': 'تم التخطي',
  '(file missing)': '(الملف غير موجود)',
  '(playback failed)': '(تعذر التشغيل)',
  'Scan a folder': 'فحص مجلد',
  'Add files': 'إضافة ملفات',
  'Add folder': 'إضافة مجلد',
  'Cancel sleep timer': 'إلغاء مؤقت النوم',
  'Cancel': 'إلغاء',
  'Retry': 'إعادة المحاولة',
  'Start fresh': 'البدء من جديد',
  'Your saved data could not be read': 'تعذرت قراءة بياناتك المحفوظة',
  'The saved file was kept as': 'حُفظ الملف القديم باسم',
  'Copied the file name': 'نُسخ اسم الملف',
  'Copy the log path': 'نسخ مسار السجل',
  'Copied the log path': 'نُسخ مسار السجل',
  'The log path is not available on this build': 'مسار السجل غير متاح في هذه النسخة',
  'The queue and the library start empty. The saved file that could not be read stays on disk.':
      'تبدأ قائمة الانتظار والمكتبة فارغتين. الملف المحفوظ الذي تعذرت قراءته يبقى على القرص.',
  'Clear playlist': 'مسح قائمة التشغيل',
  'Every track leaves the queue. You can undo this once.': 'كل مقطع هيخرج من القائمة. تقدر ترجّعه مرة واحدة.',
  'Lock-screen controls need the notification permission. Turn it on in '
          'Settings.':
      'أزرار التحكم على شاشة القفل تحتاج إذن الإشعارات. شغّله من الإعدادات.',
  'Got it': 'تمام',
  'Clear': 'تفريغ',
  'Export as M3U': 'تصدير كـ M3U',
  'Import M3U playlist': 'استيراد قائمة M3U',
  'Play next': 'تشغيل التالي',
  'Playlist cleared': 'تم مسح القائمة',
  'Queue': 'قائمة الانتظار',
  'Tap a playlist to play it': 'اضغط على قائمة لتشغيلها',
  'Save changes': 'حفظ التعديلات',
  'Save changes to': 'حفظ التعديلات في',
  'Unsaved changes': 'تعديلات غير محفوظة',
  'Discard': 'تجاهل',
  'No playlists yet': 'لا توجد قوائم بعد',
  'Rename': 'إعادة تسمية',
  'Duplicate': 'نسخ',
  'Delete': 'حذف',
  'Playlist actions': 'خيارات القائمة',
  'Rename playlist': 'إعادة تسمية القائمة',
  'New playlist': 'قائمة جديدة',
  'New playlist from the queue': 'قائمة جديدة من قائمة الانتظار',
  'New empty playlist': 'قائمة فارغة جديدة',
  'That name is already used': 'هذا الاسم مستخدم بالفعل',
  'Not available while a filter is active. Both act on the whole playlist.':
      'غير متاح أثناء تفعيل التصفية. تعمل الأداتان على القائمة كاملة.',
  'Find a playlist': 'ابحث عن قائمة',
  'No playlist matches that name': 'لا توجد قائمة بهذا الاسم',
  'Remove': 'إزالة',
  'Removed "{}"': 'تم حذف «{}»',
  'Remove the missing tracks': 'إزالة المقطوعات المفقودة',
  'Delete the whole playlist': 'حذف القائمة كلها',
  'removed': 'عنصر محذوف',
  'Selected': 'المحدد',
  'tracks': 'مقاطع',
  'track': 'مقطع',
  // The forms the count needs and English never asks for: zero is named, two
  // is a dual, and eleven and up take the singular accusative.
  'No tracks': 'لا مقاطع',
  'No results': 'لا نتائج',
  'One result': 'نتيجة واحدة',
  'Two results': 'نتيجتان',
  'result (eleven or more)': 'نتيجة',
  'One track': 'مقطع واحد',
  'Two tracks': 'مقطعان',
  'track (eleven or more)': 'مقطعًا',
  'albums': 'ألبومات',
  'album': 'ألبوم',
  'No albums': 'لا ألبومات',
  'One album': 'ألبوم واحد',
  'Two albums': 'ألبومان',
  'album (eleven or more)': 'ألبومًا',
  // The library groups albums and artists by these three names, so they are
  // stored in English and translated where they are shown.
  'Unknown album': 'ألبوم غير معروف',
  'Unknown artist': 'فنان غير معروف',
  'Various artists': 'فنانون متعددون',
  'Select tracks': 'تحديد مقاطع',
  'Move up': 'تحريك لأعلى',
  'Move down': 'تحريك لأسفل',
  'Move to top': 'تحريك للأول',
  'Move to bottom': 'تحريك للآخر',
  'Done': 'تم',
  'Save playlist': 'حفظ القائمة',
  'Save current playlist': 'حفظ القائمة الحالية',
  'Playlist library': 'مكتبة القوائم',
  'Save': 'حفظ',
  'Sort by album': 'ترتيب حسب الألبوم',
  'Sort by artist': 'ترتيب حسب الفنان',
  'Sort by file name': 'ترتيب حسب اسم الملف',
  'Sort by length': 'ترتيب حسب المدة',
  'Sort by title': 'ترتيب حسب العنوان',
  'My order': 'ترتيبي',
  'Sorted by title': 'تم الترتيب حسب العنوان',
  'Sorted by artist': 'تم الترتيب حسب الفنان',
  'Sorted by album': 'تم الترتيب حسب الألبوم',
  'Sorted by file name': 'تم الترتيب حسب اسم الملف',
  'Sorted by length': 'تم الترتيب حسب المدة',
  'Back to your own order': 'رجعت لترتيبك',
  'Name': 'الاسم',
  'Search title, artist, album': 'ابحث بالعنوان أو الفنان أو الألبوم',
  'Undo': 'تراجع',
  'Empty playlist': 'قائمة فارغة',
  'This playlist is empty.': 'هذه القائمة فارغة.',
  'track removed': 'مقطع محذوف',
  'tracks removed': 'مقاطع محذوفة',
  'Appearance': 'المظهر',
  'Equalizer': 'المعادل الصوتي',
  'Mute (M)': 'كتم (M)',
  'Unmute (M)': 'إلغاء الكتم (M)',
  'Next': 'التالي',
  'Previous': 'السابق',
  'Playback speed': 'سرعة التشغيل',
  // The shortcuts sheet still names the key this way; the buttons carry their
  // state in their own tooltips.
  'Shuffle': 'عشوائي',
  // Short on purpose: the tools row gives up its words rather than wrap, so a
  // long label turns the chip icon-only and the state disappears with it.
  'A-B loop': 'تكرار بين النقطتين A وB',
  'A-B on': 'تكرار A-B',
  'A set': 'من A',
  // The A-B chip says what it is for, what the next press will do, and what a
  // press that was refused needs instead. The chip's own word stays the
  // feature's name - "A-B" - because that is what every player calls it and
  // what fits in a row that gives up its words rather than wrap.
  'Loop a section of the track: press to set the start': 'تكرار جزء من المقطع: اضغط لتحديد البداية',
  'Press to set the end of the loop. Long-press to cancel.': 'اضغط لتحديد نهاية التكرار. اضغط مطوّل للإلغاء.',
  'Press to cancel the loop': 'اضغط لإلغاء التكرار',
  'Loop starts at {} - play on, then press A-B at the end of the section': 'بداية التكرار عند {}. شغّل الأغنية واضغط A-B عند نهاية الجزء',
  'Looping from {} to {} - press A-B to cancel': 'التكرار شغال من {} إلى {}. اضغط A-B للإلغاء',
  'Loop cleared': 'تم إلغاء التكرار',
  'B has to come after A - play on a little, then press again': 'النقطة B لازم تيجي بعد A. شغّل شوية كمان واضغط تاني',
  'Shuffle on (S)': 'العشوائي مفعّل (S)',
  'Shuffle off (S)': 'العشوائي متوقف (S)',
  'Repeat off (R)': 'التكرار متوقف (R)',
  'Repeat all (R)': 'تكرار الكل (R)',
  'Repeat one (R)': 'تكرار مقطع واحد (R)',
  'Track actions': 'خيارات المقطع',
  'Mini player': 'المشغل المصغر',
  'Full player': 'المشغل الكامل',
  'Pause': 'إيقاف مؤقت',
  'Quit': 'خروج',
  'Minimise': 'تصغير',
  // Two buttons, so two labels: the dash puts the window in the taskbar, and
  // this one takes it out of the taskbar and leaves the tray icon. The wording
  // is the tray menu's own ("منطقة الإشعارات"), so the button and the menu line
  // it mirrors say the same thing.
  'Minimise to tray': 'تصغير إلى منطقة الإشعارات',
  'Maximise': 'تكبير',
  'Restore': 'استعادة',
  'System title bar': 'شريط عنوان النظام',
  'Could not play this track': 'تعذّر تشغيل هذه المقطوعة',
  "Use the Windows title bar instead of the app's own":
      'استخدم شريط عنوان ويندوز بدلًا من شريط التطبيق',
  'Open in the tray': 'افتح في شريط النظام',
  'The window starts hidden, and the tray icon brings it back': 'النافذة تبدأ مخفية، وأيقونة شريط النظام ترجّعها',
  'Default speed': 'السرعة الافتراضية',
  'Add music': 'إضافة موسيقى',
  'Skip duration': 'مدة التخطي',
  'List font size': 'حجم خط القائمة',
  'Small': 'صغير',
  'Normal': 'عادي',
  'Large': 'كبير',
  'Reset all settings': 'إعادة ضبط كل الإعدادات',
  'Back to the app as it was installed. Your files, playlists and queue are not touched.': 'العودة بالتطبيق كما كان عند التثبيت. ملفاتك وقوائمك وقائمة التشغيل لا تتأثر.',
  'Every setting goes back to how the app was installed. Your files, playlists and queue stay.': 'كل الإعدادات ترجع كما كانت عند التثبيت. ملفاتك وقوائمك وقائمة التشغيل تبقى.',
  'Skip back {} seconds': 'رجوع {} ثوانٍ',
  'Skip forward {} seconds': 'تقديم {} ثوانٍ',
  'Resume where you left off': 'استكمال من آخر موضع',
  'Each file opens at the point it was last left, not only the long ones': 'كل ملف يُفتح من النقطة التي تُرك عندها، وليس الملفات الطويلة فقط',
  'Default repeat': 'التكرار الافتراضي',
  'Default shuffle': 'العشوائي الافتراضي',
  'Stalled': 'متوقف مؤقتًا',
  'Show window': 'إظهار النافذة',
  'Hide to tray': 'إخفاء إلى منطقة الإشعارات',
  'Search (Ctrl+F)': 'بحث (Ctrl+F)',
  'Album': 'الألبوم',
  'Play': 'تشغيل',
  'Theme': 'السمة',
  'Accent colour': 'لون التمييز',
  'GexoPlayer ready': 'GexoPlayer جاهز',
  'Settings': 'الإعدادات',
  'Your library could not be saved': 'تعذّر حفظ مكتبتك',
  'That track could not be played': 'تعذّر تشغيل هذا المقطع',
  'That lyric line is past the end of the track':
      'سطر الكلمات هذا بعد نهاية المقطع',
  'ReplayGain (from the file tags)':
      'موازنة مستوى الصوت من وسوم الملف (ReplayGain)',
  'Your settings could not be saved': 'تعذر حفظ إعداداتك',
  'Your tag edits could not be saved': 'تعذّر حفظ تعديلات الوسوم',
  'Your tag edits could not be loaded': 'تعذّر تحميل تعديلات الوسوم',
  'Language': 'اللغة',
  'Show remaining time': 'عرض الوقت المتبقي',
  'Show total time': 'عرض المدة الإجمالية',
  'Track fade': 'تلاشي بين المقطوعات',
  '{} s': '{} ث',
  'Playlist is empty': 'القائمة فارغة',
  'No files selected': 'لم يتم اختيار ملفات',
  'Sleep': 'نوم',
  'Time remaining: {}': 'الوقت المتبقي: {}',
  'Modern': 'حديث',
  'Classic': 'كلاسيكي',
  'Ocean': 'محيط',
  'Sunset': 'غروب',
  'Forest': 'غابة',
  'Light': 'فاتح',
  'Off': 'إيقاف',
  'Edit tags': 'تعديل الوسوم',
  'Edit tags: {}': 'تعديل الوسوم: {}',
  'Title': 'العنوان',
  'Artist': 'الفنان',
  'Genre': 'النوع',
  'Year': 'السنة',
  'Track number': 'رقم المقطع',
  'Reset to file tags': 'العودة لوسوم الملف',
  'Saved in GexoPlayer only; the audio file is not changed.':
      'يُحفظ داخل GexoPlayer فقط؛ ملف الصوت لا يتغير.',
  'Genres': 'أنواع',
  'Unknown genre': 'نوع غير معروف',
  'Position': 'الموضع',
  'Position unknown': 'الموضع غير معروف',
  'Volume': 'مستوى الصوت',
  'Add folder to library': 'إضافة مجلد إلى المكتبة',
  'Play all': 'تشغيل الكل',
  'Add to queue': 'إضافة إلى الطابور',
  'Remove favorite': 'إزالة من المفضلة',
  'Add favorite': 'إضافة إلى المفضلة',
  'Albums': 'ألبومات',
  'Artists': 'فنانين',
  'Folders': 'مجلدات',
  'Favorites': 'مفضلة',
  'Recent': 'حديثة',
  'Playlists': 'قوائم',
  'Deleted': 'تم الحذف',
  'Search the whole library': 'ابحث في المكتبة كلها',
  'Type to search titles, artists, albums and genres':
      'اكتب للبحث في العناوين والفنانين والألبومات والأنواع',
  'Nothing matches that': 'لا شيء يطابق ذلك',
  'The playing track is hidden by the search': 'المقطع الحالي مخفي بسبب البحث',
  'Up next': 'المقاطع التالية',
  'Playing {} of {}': 'المقطع {} من {}',
  // Kept short so it does not break and leave one word alone on its line.
  'Play, pause, next, previous, stop': 'تشغيل، إيقاف، التالي، السابق',
  'On': 'تشغيل',
  'Added {} from folder': 'أُضيف {} من المجلد',
  'Imported {}': 'تم استيراد {}',
  '{} were not written: their names contain a line break':
      'لم تُكتب {}: أسماؤها تحتوي على سطر جديد',
  '{} in that playlist could not be read':
      'تعذّرت قراءة {} في قائمة التشغيل هذه',
  'Playlist saved: {}': 'تم حفظ القائمة: {}',
  'Saved playlist "{}"': 'تم حفظ القائمة «{}»',
  'Stop after {} min': 'الإيقاف بعد {} دقيقة',
  'Stop after {} minutes': 'الإيقاف بعد {} دقائق',
  'Mute': 'كتم الصوت',
  // Equalizer preset names. These describe a sound, not a product.
  'Flat': 'مسطّح',
  'Classical': 'كلاسيكي',
  'Club': 'نادي',
  'Dance': 'رقص',
  'Full bass': 'باس كامل',
  'Full bass & treble': 'باس وتريبل كامل',
  'Full treble': 'تريبل كامل',
  'Laptop / headphones': 'حاسوب / سماعات',
  'Large hall': 'قاعة كبيرة',
  'Live': 'مباشر',
  'Party': 'حفلة',
  'Pop': 'بوب',
  'Reggae': 'ريجي',
  'Rock': 'روك',
  'Ska': 'سكا',
  'Soft': 'ناعم',
  'Soft rock': 'روك ناعم',
  'Techno': 'تكنو',
  // Arabic puts the verb first: "أُضيف 12" is how a count is reported, and
  // "12 أضيف" is the English order wearing Arabic words.
  'Library: {} added, {} updated, {} removed':
      'المكتبة: أُضيف {}، حُدّث {}، حُذف {}',
  ', {} with no tags': '، {} بلا وسوم',
  'Nothing queued after this track': 'لا شيء بعد هذا المقطع',
  'Repeat the list and it starts again.': 'كرّر القائمة لتعود من البداية.',
  'Repeat the list': 'كرّر القائمة',
  '{} found': '{} نتيجة',
  'Try a shorter word.': 'جرّب كلمة أقصر.',
  'Clear search': 'مسح البحث',
  'Add a folder of audio files to fill it.':
      'أضف مجلدًا من الملفات الصوتية لتملأه.',
  'Make one from the queue, or start an empty one.':
      'أنشئ واحدة من قائمة الانتظار، أو ابدأ بواحدة فارغة.',
  'Make one below to get started.': 'أنشئ واحدة بالأسفل للبدء.',
  "Open a track's menu, choose Add favorite, and it lands here.":
      'افتح قائمة أي مقطع واختر إضافة إلى المفضلة ليصل إلى هنا.',
  'Play something and it shows up here.': 'شغّل أي شيء ليظهر هنا.',
  'results': 'نتائج',
  'lines': 'أسطر',
  'line (eleven or more)': 'سطرًا',
  'line': 'سطر',
  'No lines': 'لا أسطر',
  'One line': 'سطر واحد',
  'Two lines': 'سطران',
  'result': 'نتيجة',
  'Keyboard shortcuts': 'اختصارات لوحة المفاتيح',
  'Play or pause': 'تشغيل أو إيقاف مؤقت',
  'Next / previous track': 'المقطع التالي / السابق',
  'Seek 5 seconds': 'تقديم أو تأخير 5 ثوان',
  'Seek 30 seconds': 'تقديم أو تأخير 30 ثانية',
  'Volume up / down': 'رفع أو خفض الصوت',
  'Move the playing track': 'لتحريك المقطع الحالي',
  'Remove the playing track': 'لحذف المقطع الحالي',
  'Repeat off / all / one': 'تكرار: إيقاف / الكل / واحد',
  'Search the queue': 'البحث في القائمة',
  'Close the search': 'إغلاق البحث',
  'Media keys': 'مفاتيح الوسائط',
  'Remove missing': 'حذف المفقود',
  'Remove duplicates': 'حذف المكرر',
  'missing': 'مفقود',
  'Recently played': 'شُغلت مؤخرًا',
  'Most played': 'الأكثر تشغيلًا',
  'Recently added': 'أضيفت مؤخرًا',
  'That list is empty': 'هذه القائمة فارغة',
  'Now playing': 'قيد التشغيل',
  'Reset': 'إعادة ضبط',
  'No lyrics found\n(add a .lrc file next to the track)':
      'لا توجد كلمات\n(أضف ملف .lrc بجانب المقطع)',
  // The first line on its own: the band measures this one against its box and
  // says nothing when even it does not fit, so it is a key of its own rather than
  // a prefix of the pair above.
  'No lyrics found': 'لا توجد كلمات',
  'No saved playlists. Use "Save playlist" in the player menu.':
      'لا توجد قوائم محفوظة. استخدم "حفظ القائمة" من قائمة المشغل.',
  'About GexoPlayer': 'حول GexoPlayer',
  'Version': 'الإصدار',
  'License': 'الرخصة',
  'Website': 'الموقع',
};
