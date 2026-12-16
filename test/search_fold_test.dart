import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/text_fold.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// Arabic is typed several ways and tagged several ways. A search box that
/// only does `toLowerCase().contains()` finds almost none of it: this pins the
/// fold down with real pairs rather than with the function's own output.
void main() {
  setUpAll(loadTestFonts);

  GxTrack tk(String path, String title, {String? artist, String? album}) =>
      GxTrack(path, title)
        ..artist = artist
        ..album = album
        ..duration = const Duration(seconds: 60)
        ..metaLoaded = true;

  group('the fold', () {
    void same(String a, String b) => expect(
      foldForSearch(a),
      foldForSearch(b),
      reason: '"$a" and "$b" must fold to the same text',
    );

    test('hamza forms and the bare alef are one letter', () {
      same('أحمد', 'احمد');
      same('إبراهيم', 'ابراهيم');
      same('آدم', 'ادم');
    });

    test('ta marbuta and ha are one letter', () {
      same('فاطمة', 'فاطمه');
    });

    test('alef maqsura and ya are one letter', () {
      same('مصطفى', 'مصطفي');
    });

    test('a space is not a letter', () {
      same('عبد الله', 'عبدالله');
    });

    test('tashkeel and tatweel are dropped', () {
      same('مُحَمَّد', 'محمد');
      same('مـحـمـد', 'محمد');
    });

    test('Persian yeh and kaf fold to their Arabic letters', () {
      same('علي', 'علی');
      same('كتاب', 'کتاب');
    });

    test('Arabic-Indic digits fold to ASCII', () {
      same('٣', '3');
      same('٢٠٢٤', '2024');
    });

    test('Latin case folds, and unrelated letters stay apart', () {
      same('Night Drive', 'night drive');
      expect(foldForSearch('احمد'), isNot(foldForSearch('احمدو')));
      expect(foldForSearch('ب'), isNot(foldForSearch('ت')));
    });
  });

  group('playlist search', () {
    GxPlaylist withTracks() {
      final p = GxPlaylist();
      p.tracks.addAll([
        tk('/a.mp3', 'أحمد'),
        tk('/b.mp3', 'عبدالله'),
        tk('/c.mp3', 'مصطفى'),
        tk('/d.mp3', 'Night Drive', artist: 'Gexo'),
      ]);
      return p;
    }

    List<String> found(GxPlaylist p, String q) => [
      for (final i in p.search(q)) p.tracks[i].title,
    ];

    test('a bare alef query finds a hamza tag', () {
      expect(found(withTracks(), 'احمد'), ['أحمد']);
    });

    test('a spaced query finds an unspaced tag', () {
      expect(found(withTracks(), 'عبد الله'), ['عبدالله']);
    });

    test('a ya query finds an alef maqsura tag', () {
      expect(found(withTracks(), 'مصطفي'), ['مصطفى']);
    });

    test('a query with tashkeel finds a bare tag, and the reverse', () {
      final p = GxPlaylist()..tracks.add(tk('/e.mp3', 'مُحَمَّد'));
      expect(
        [for (final i in p.search('محمد')) p.tracks[i].title],
        ['مُحَمَّد'],
      );
      final q = GxPlaylist()..tracks.add(tk('/f.mp3', 'محمد'));
      expect(
        [for (final i in q.search('مُحَمَّد')) q.tracks[i].title],
        ['محمد'],
      );
    });

    test('the track keeps the title it was tagged with', () {
      final p = withTracks();
      p.search('احمد');
      // Matching is a fold; display is the original string.
      expect(p.tracks.first.title, 'أحمد');
    });

    test('Latin search still works, and an empty query matches everything', () {
      expect(found(withTracks(), 'night drive'), ['Night Drive']);
      expect(withTracks().search('  ').length, 4);
    });
  });

  group('library search', () {
    GxLibrary lib() {
      final l = GxLibrary();
      l.entries['/1'] = GxEntry('/1', 'أحمد', artist: 'فاطمة');
      l.entries['/2'] = GxEntry('/2', 'Amber', genre: 'Jazz');
      return l;
    }

    test('finds a hamza title from a bare query, and an artist too', () {
      expect(lib().search('احمد').single.title, 'أحمد');
      expect(lib().search('فاطمه').single.title, 'أحمد');
    });

    test('leaves the entry as it was', () {
      final l = lib();
      l.search('احمد');
      expect(l.entries['/1']!.title, 'أحمد');
      expect(l.entries['/1']!.artist, 'فاطمة');
    });
  });

  group('the queue filter', () {
    Future<void> openSearch(WidgetTester tester) async {
      await tester.tap(find.byTooltip(tr('Search (Ctrl+F)')));
      await tester.pump();
    }

    Future<void> pumpQueue(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: [
              tk('/0.mp3', 'أحمد'),
              tk('/1.mp3', 'Amber'),
              tk('/2.mp3', 'مصطفى'),
            ],
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('a filter that hides the playing track says so, and clears in '
        'one tap', (tester) async {
      await pumpQueue(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'amber');
      await tester.pump();
      // The playing track is Track 1 "أحمد": not a match, so the row is gone.
      expect(find.text('Amber'), findsWidgets);
      expect(
        find.byKey(const ValueKey('queue-playing-hidden')),
        findsOneWidget,
      );
      expect(
        find.text(tr('The playing track is hidden by the search')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('queue-show-playing')));
      await tester.pump();
      expect(find.byKey(const ValueKey('queue-playing-hidden')), findsNothing);
      expect(find.text('أحمد'), findsWidgets);
    });

    testWidgets('no notice when the playing track is one of the matches', (
      tester,
    ) async {
      await pumpQueue(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'احمد');
      await tester.pump();
      expect(find.byKey(const ValueKey('queue-playing-hidden')), findsNothing);
    });

    testWidgets('the count shows its number, in both locales', (tester) async {
      await pumpQueue(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'amber');
      await tester.pump();
      // One of the three matches. The number has to be on screen: a count that
      // renders as the bare word "found" passes any test that only looks for
      // the word.
      expect(find.text('1 found'), findsOneWidget);
      expect(find.text('found'), findsNothing);

      // Arabic puts the number after the word, so the formatter is asserted
      // on its own rather than through a rebuild the harness does not do.
      GxL10n.lang = GxLang.ar;
      addTearDown(() => GxL10n.lang = GxLang.en);
      expect(trFound(1), '1 نتيجة');
      expect(trFound(12), '12 نتيجة');
      // The noun follows the number: 3 to 10 take the plural, and zero and two
      // are named rather than counted. Measured before the fix: "3 نتيجة".
      expect(trFound(3), '3 نتائج');
      expect(trFound(10), '10 نتائج');
      expect(trFound(103), '103 نتائج');
      expect(trFound(111), '111 نتيجة');
      expect(trFound(0), 'لا نتائج');
      expect(trFound(2), 'نتيجتان');
      GxL10n.lang = GxLang.en;
      expect(trFound(1), '1 found');
      expect(trFound(12), '12 found');
    });

    testWidgets('the Arabic fold finds a track in the queue', (tester) async {
      await pumpQueue(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'مصطفي');
      await tester.pump();
      expect(find.text('مصطفى'), findsOneWidget);
      expect(find.text('Amber'), findsNothing);
    });
  });
}
