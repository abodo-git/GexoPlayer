import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';

/// Arabic counts inflect four ways, and a count helper that prints "2 مقاطع"
/// or "0 مقاطع" is writing English grammar in Arabic words.
void main() {
  tearDown(() => GxL10n.lang = GxLang.en);

  group('Arabic', () {
    setUp(() => GxL10n.lang = GxLang.ar);

    test('zero is named, not pluralised', () {
      expect(trTracks(0), 'لا مقاطع');
      expect(trAlbums(0), 'لا ألبومات');
    });

    test('one and two are words, not digits', () {
      expect(trTracks(1), 'مقطع واحد');
      expect(trTracks(2), 'مقطعان');
      expect(trAlbums(2), 'ألبومان');
    });

    test('results follow the same rules', () {
      expect(trResults(0), 'لا نتائج');
      expect(trResults(1), 'نتيجة واحدة');
      expect(trResults(2), 'نتيجتان');
      expect(trResults(7), '7 نتائج');
      expect(trResults(12), '12 نتيجة');
    });

    test('three to ten take the broken plural', () {
      expect(trTracks(3), '3 مقاطع');
      expect(trTracks(10), '10 مقاطع');
      expect(trAlbums(4), '4 ألبومات');
    });

    test('eleven and up take the singular accusative', () {
      expect(trTracks(11), '11 مقطعًا');
      expect(trTracks(99), '99 مقطعًا');
    });

    test('hundreds follow their last two digits', () {
      expect(trTracks(100), '100 مقطع');
      expect(trTracks(103), '103 مقاطع');
      expect(trTracks(111), '111 مقطعًا');
    });
  });

  test('a folder that went away says so, and says where the marks went', () {
    final gone = trScanGone(3);
    expect(gone, contains('not there any more'));
    expect(gone, contains('3 tracks'));
    expect(
      gone,
      contains('marks are kept'),
      reason: 'the rows go, the favourites and plays do not: the sentence has '
          'to say so or it reads as lost work',
    );
    expect(
      trScanGone(0),
      'That folder is not there any more.',
      reason: 'nothing was removed, so there is no count to report',
    );
    expect(
      trScanGone(1),
      contains('1 track '),
      reason: 'one track is not "1 tracks"',
    );
  });

  test('a half-read folder is not reported as nothing', () {
    // The app saw files; telling the person "could not read that folder" and
    // nothing else would deny what it indexed.
    final half = trScanReport(
      added: 2,
      updated: 0,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 2,
      error: 'Permission denied',
    );
    expect(half, contains('indexed'));
    expect(half, contains('2 tracks'));
    expect(half, contains('nothing was removed'));
    final none = trScanReport(
      added: 0,
      updated: 0,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 0,
      error: 'Permission denied',
    );
    expect(none, contains('allowed to open it'));
    expect(none, contains('nothing was removed'));
  });

  test('a scan report tells the three outcomes apart', () {
    final plain = trScanReport(
      added: 2,
      updated: 1,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 2,
    );
    expect(plain, contains('2 added'));

    final gone = trScanReport(
      added: 0,
      updated: 0,
      removed: 40,
      failed: 0,
      unreadable: const [],
      rootGone: true,
      found: 0,
    );
    expect(gone, contains('not there any more'));
    expect(gone, isNot(contains('added')));

    final blocked = trScanReport(
      added: 0,
      updated: 0,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 0,
      error: 'Permission denied',
    );
    expect(blocked, contains('nothing was removed'));
    expect(blocked, contains('allowed to open it'),
        reason: 'the sentence says what to do about it: permissions');

    final unreadable = trScanReport(
      added: 1,
      updated: 0,
      removed: 0,
      failed: 2,
      unreadable: const ['/music/a.mp3', '/music/b.flac'],
      rootGone: false,
      found: 2,
    );
    expect(
      unreadable,
      contains('a.mp3'),
      reason: 'the person has to know which files came back as file names',
    );
    expect(unreadable, contains('b.flac'));
    expect(unreadable, contains('2 with no tags'));
  });

  test('a scan that changes nothing and a folder with no music are told apart',
      () {
    final empty = trScanReport(
      added: 0,
      updated: 0,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 0,
    );
    expect(empty, contains('no music in it'));

    final unchanged = trScanReport(
      added: 0,
      updated: 0,
      removed: 0,
      failed: 0,
      unreadable: const [],
      rootGone: false,
      found: 40,
    );
    expect(unchanged, contains('Nothing changed'));
    expect(
      unchanged,
      isNot(contains('no music')),
      reason: 'forty files were found: the folder is not empty, nothing moved',
    );
  });

  test('English keeps its two forms', () {
    expect(trTracks(0), '0 tracks');
    expect(trTracks(1), '1 track');
    expect(trTracks(2), '2 tracks');
    expect(trAlbums(1), '1 album');
    expect(trAlbums(4), '4 albums');
    expect(trResults(1), '1 result');
    expect(trResults(5), '5 results');
  });
}
