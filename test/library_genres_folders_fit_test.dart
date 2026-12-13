import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The Genres and Folders tabs at 2x, in both languages.
///
/// Two more tiles, each a leading icon, a name and a count. The Genres title is
/// translated and the Folders title is a path - the longest string in the library
/// that is not a track name - and both sit above a small count line in a dense
/// tile. At 2x they are twice as tall; a line given less height than it needs is
/// cut with nothing reported, and a row that does not grow leaves the count
/// underneath the name.
///
/// Thresholds, named first, in every case:
///   - the tab draws rows, and every name and count needs no more height than its
///     box gives it;
///   - each row is at least 44 tall;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic for Genres, and at
/// 420x600 at 2x and 900x620 at 2x in Arabic for Folders: rows 64 tall at 1x and
/// 89 to 90 at 2x, every name and count given the height it needs. A guard.
///
/// Then the floor, 360x480 at 2x in both languages, both tabs: rows 89 in
/// English and 90 in Arabic, no line given less height than it needs, no
/// overflow.
///
/// The Folders row is the one with a real finding. The fixture's paths fit
/// anywhere, so a second pair of cases uses the paths a user has. Measured at
/// the floor: a path needed 701 pixels and was given 280, so the row painted its
/// beginning and ellipsized its end - and the end is the folder's own name, the
/// only part that tells two folders under the same parent apart. Two folders
/// read the same on screen with nothing reported as an overflow.
///
/// Fixed in the row, not in the test: the folder's name is the title, and the
/// path it came from sits under the count, shortened from the front by dropping
/// whole leading segments until a TextPainter says it fits the width the row
/// gives it, at the text scale in force. At the floor the two pairs now read
/// "Parachutes | 1 track, …/Coldplay" against "The Bends | 1 track, …/Radiohead",
/// and "Coldplay | 1 track, …/Downloads" against "Coldplay | 1 track, …/Music",
/// in both languages, with no line cut short.
///
/// One plant for this: the title put back to the whole path. Four cases fail with
/// "a line that names the folder is cut short at the floor", which is the defect
/// the pair exists for.
///
/// One plant for the older cases: the genre count line put in a fixed 6-pixel box. The three Genres
/// cases fail - "8 tracks needs 34.0, has 6.0" at 2x, "needs 17.0, has 6.0" at
/// 1x, and "8 مقاطع needs 35.0, has 6.0" in Arabic - while both Folders cases
/// still pass, which is what shows the cases measure their own tab and not a
/// shared surface.
Future<void> openTab(WidgetTester tester, Size size, double scale, GxLang lang,
    String tab,
    {List<String>? paths}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  if (paths != null) {
    for (final path in paths) {
      lib.entries[path] = GxEntry(
        path,
        path.split('/').last,
        artist: 'Artist',
        album: 'Album',
        genre: 'Rock',
      )..durationMs = 200000;
    }
  }
  for (var a = 0; paths == null && a < 4; a++) {
    for (var t = 0; t < 2; t++) {
      final path = '/music/album${a.toString().padLeft(2, '0')}/'
          'track_$t.mp3';
      lib.entries[path] = GxEntry(
        path,
        'Track ${t + 1}',
        artist: 'Artist ${a.toString().padLeft(2, '0')}',
        album: 'Album ${a.toString().padLeft(2, '0')}',
        genre: 'Rock',
      )..durationMs = 200000;
    }
  }
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: LibraryPage(
      library: lib,
      palette: modernPalette,
      onChanged: () {},
      onPlay: (t, s) async {},
      onAdd: (t) async {},
      onPlayNext: (t) async {},
    ),
  ));
  await tester.pumpAndSettle();
  final f = find.text(tab).first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang, String)>[
    (const Size(420, 600), 1.0, GxLang.en, 'Genres'),
    (const Size(420, 600), 2.0, GxLang.en, 'Genres'),
    (const Size(420, 600), 2.0, GxLang.ar, 'Genres'),
    (const Size(420, 600), 2.0, GxLang.en, 'Folders'),
    (const Size(900, 620), 2.0, GxLang.ar, 'Folders'),
    // The floor, both tabs, both languages. The Folders title is the one line in
    // the library that can run out of width, so its cases also say what the row
    // still shows when it does.
    (const Size(360, 480), 2.0, GxLang.en, 'Genres'),
    (const Size(360, 480), 2.0, GxLang.ar, 'Genres'),
    (const Size(360, 480), 2.0, GxLang.en, 'Folders'),
    (const Size(360, 480), 2.0, GxLang.ar, 'Folders'),
  ]) {
    testWidgets('the ${c.$4} rows hold their text at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      // The tab label is translated, so the language has to be set before the
      // name is asked for - otherwise the fixture looks for the English label on
      // an Arabic page and finds nothing.
      GxL10n.lang = c.$3;
      final tab = c.$4 == 'Genres' ? tr('Genres') : tr('Folders');
      await openTab(tester, c.$1, c.$2, c.$3, tab);

      final rows = find.byType(ListTile).evaluate().toList();
      expect(rows, isNotEmpty, reason: 'the ${c.$4} tab drew no row');

      final clipped = <String>[];
      var texts = 0;
      var shortest = double.infinity;
      for (final r in rows) {
        final rr = tester.getRect(find.byWidget(r.widget));
        if (rr.height > 0 && rr.height < shortest) shortest = rr.height;
        for (final e in find
            .descendant(
              of: find.byWidget(r.widget),
              matching: find.byType(Text),
            )
            .evaluate()) {
          final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          texts++;
          if (need > rb.size.height + 0.5) {
            clipped.add('"${(e.widget as Text).data}" needs '
                '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
          }
        }
      }
      // A path that runs out of width is ellipsized at its end, which is where
      // the folder's own name lives: what is left is the parent chain every
      // sibling folder shares. Recorded here, not asserted, because the fix for
      // it is a layout decision and this case has to say what it saw.
      final cut = <String>[];
      for (final e in find
          .descendant(of: find.byType(ListTile), matching: find.byType(Text))
          .evaluate()) {
        final t = e.widget as Text;
        if (t.maxLines != 1 || t.overflow != TextOverflow.ellipsis) continue;
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicWidth(double.infinity);
        if (need > rb.size.width + 0.5) {
          cut.add('"${t.data}" needs ${need.toStringAsFixed(0)}, '
              'has ${rb.size.width.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('${c.$4} ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${rows.length} rows, shortest '
          '${shortest.toStringAsFixed(1)}, $texts texts, '
          '${clipped.length} clipped, ${cut.length} cut by width, '
          'overflow ${overflow ?? "none"}');
      if (cut.isNotEmpty) {
        // ignore: avoid_print
        print('  cut: ${cut.join("; ")}');
      }

      expect(texts, greaterThan(0),
          reason: 'the rows drew no text to measure');
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by their row: '
              '${clipped.join("; ")}');
      expect(shortest, greaterThanOrEqualTo(44),
          reason: 'the shortest row is ${shortest.toStringAsFixed(1)} tall');
      expect(overflow, isNull, reason: 'the ${c.$4} tab overflowed at 2x');
    });
  }

  // The fixture above uses paths short enough to fit anywhere, which is not the
  // library a real user has. The Folders row used to be the whole path in one
  // line, ellipsized at its end - and the end is the folder's own name, the one
  // part that tells two folders with the same parent apart. Two pairs decide it:
  // siblings under a long parent, and two folders with the same name under
  // different parents.
  for (final lang in <GxLang>[GxLang.en, GxLang.ar]) {
    for (final pair in <(String, List<String>)>[
      ('siblings under one parent', <String>[
        '/storage/emulated/0/Music/Albums/Coldplay/Parachutes/01.mp3',
        '/storage/emulated/0/Music/Albums/Radiohead/The Bends/01.mp3',
      ]),
      ('the same name under two parents', <String>[
        '/storage/emulated/0/Music/Coldplay/01.mp3',
        '/storage/emulated/0/Downloads/Coldplay/01.mp3',
      ]),
    ]) {
      testWidgets('two folders stay apart at the floor: ${pair.$1}, 360x480 '
          'at 2x ${lang.name}', (tester) async {
        GxL10n.lang = lang;
        await openTab(tester, const Size(360, 480), 2.0, lang, tr('Folders'),
            paths: pair.$2);

        // What is on screen, not what the widget was handed: a Text carries its
        // whole string whatever the row does with it. Width given against width
        // needed says whether the painted line stops short.
        final rows = <String>[];
        final cut = <String>[];
        for (final tile in find.byType(ListTile).evaluate()) {
          final parts = <String>[];
          for (final e in find
              .descendant(
                  of: find.byWidget(tile.widget), matching: find.byType(Text))
              .evaluate()) {
            final t = e.widget as Text;
            final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
            final need = rb.getMaxIntrinsicWidth(double.infinity);
            parts.add(t.data ?? '');
            if (need > rb.size.width + 0.5) {
              cut.add('"${t.data}" needs ${need.toStringAsFixed(0)}, '
                  'has ${rb.size.width.toStringAsFixed(0)}');
            }
          }
          rows.add(parts.join(' | '));
        }
        // ignore: avoid_print
        print('folders at the floor ${lang.name} (${pair.$1}): '
            '${rows.join("  ///  ")}');

        expect(rows.length, 2, reason: 'two folders did not draw two rows');
        expect(rows.toSet().length, 2,
            reason: 'the two folders read the same on screen, so the row does '
                'not say which one it opens: ${rows.join("  ///  ")}');
        expect(cut, isEmpty,
            reason: 'a line that names the folder is cut short at the floor: '
                '${cut.join("; ")}');
      });
    }
  }
}