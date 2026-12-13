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
/// One plant: the genre count line put in a fixed 6-pixel box. The three Genres
/// cases fail - "8 tracks needs 34.0, has 6.0" at 2x, "needs 17.0, has 6.0" at
/// 1x, and "8 مقاطع needs 35.0, has 6.0" in Arabic - while both Folders cases
/// still pass, which is what shows the cases measure their own tab and not a
/// shared surface.
Future<void> openTab(WidgetTester tester, Size size, double scale, GxLang lang,
    String tab) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (var a = 0; a < 4; a++) {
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
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('${c.$4} ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${rows.length} rows, shortest '
          '${shortest.toStringAsFixed(1)}, $texts texts, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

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
}
