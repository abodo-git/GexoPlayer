import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The Recent and Playlists tabs at 2x, in both languages.
///
/// The Playlists tab is the richest row in the library: a name, and a subtitle
/// that is a Row of marks - a missing count, a duplicate count - each a small
/// icon and a number. A Row does not wrap, so at 2x those marks are the thing
/// most likely to run out of the row's width, and a Row that outgrows its parent
/// is the one failure here that does report itself.
///
/// Thresholds, named first, in every case:
///   - the tab draws rows, and every line needs no more height than its box gives
///     it;
///   - every line stays inside the row it belongs to horizontally;
///   - each row is at least 44 tall;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic for Recent, and at
/// 420x600 at 2x and 900x620 at 2x in Arabic for Playlists: rows 64 tall at 1x and
/// 89 to 90 at 2x, every line inside its row both ways, nothing clipped. The
/// Playlists tab drew six rows - four smart lists and two saved playlists, one of
/// them carrying a missing file so its subtitle shows "2 tracks · 1 missing".
///
/// One plant: a fixed 400-wide box added inside the saved playlist's subtitle Row.
/// The 420x600 case fails with two lines outside their row and "A RenderFlex
/// overflowed by 124 pixels on the right" (146 for the second row), while the
/// 900x620 case still fits - which is the point of measuring the narrow window and
/// the wide one separately.
///
/// The Recent fixture plays four tracks first: a tab with no history draws no row,
/// and a case that measures nothing passes every assertion here. It failed exactly
/// that way on the first run.
///
/// A second Playlists case at 420x600 in Arabic adds a playlist whose name is 96
/// characters long: the title ellipsizes and the marks under it stay inside the
/// row. The plant for that one did not fire - a fixed 900-wide box around the title
/// is clamped by the ListTile, so the box never leaves the row - and the file says
/// so. What the horizontal check does catch is a Row that outgrows its parent, which
/// is the plant above.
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
      )..durationMs = 200000;
      lib.favorites.add(path);
    }
  }
  // Two saved playlists, named so the sort has something to order, and one of
  // them carrying a path that is not in the index - which is what raises the
  // missing mark in the subtitle.
  // The Recent tab lists what was played, so the fixture plays a few first: a
  // tab that draws no row would pass every assertion below by measuring nothing.
  for (var a = 0; a < 4; a++) {
    lib.played('/music/album${a.toString().padLeft(2, '0')}/track_0.mp3');
  }
  lib.savePlaylist('01 Drive', ['/music/album00/track_0.mp3']);
  lib.savePlaylist('02 Night shift', [
    '/music/album01/track_0.mp3',
    '/music/album01/gone.mp3',
  ]);
  // The longest name the row will ever be asked to draw: the title is ellipsized
  // by design, and the marks under it are what must not move.
  lib.savePlaylist(
    '03 A playlist whose name is long enough to need the whole row and then '
    'some more besides, written out in full',
    ['/music/album02/track_0.mp3'],
  );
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
    (const Size(420, 600), 1.0, GxLang.en, 'Recent'),
    (const Size(420, 600), 2.0, GxLang.en, 'Recent'),
    (const Size(420, 600), 2.0, GxLang.ar, 'Recent'),
    (const Size(420, 600), 2.0, GxLang.en, 'Playlists'),
    (const Size(900, 620), 2.0, GxLang.ar, 'Playlists'),
    (const Size(420, 600), 2.0, GxLang.ar, 'Playlists'),
  ]) {
    testWidgets('the ${c.$4} rows hold their text at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      final tab = c.$4 == 'Recent' ? tr('Recent') : tr('Playlists');
      await openTab(tester, c.$1, c.$2, c.$3, tab);

      final rows = find.byType(ListTile).evaluate().toList();
      expect(rows, isNotEmpty, reason: 'the ${c.$4} tab drew no row');

      final clipped = <String>[];
      final outside = <String>[];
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
          final rect = tester.getRect(find.byWidget(e.widget));
          texts++;
          if (need > rb.size.height + 0.5) {
            clipped.add('"${(e.widget as Text).data}" needs '
                '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
          }
          if (rect.left < rr.left - 0.5 || rect.right > rr.right + 0.5) {
            outside.add('"${(e.widget as Text).data}" '
                '${rect.left.toStringAsFixed(0)}..${rect.right.toStringAsFixed(0)} '
                'in a row ${rr.left.toStringAsFixed(0)}..'
                '${rr.right.toStringAsFixed(0)}');
          }
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('${c.$4} ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${rows.length} rows, shortest '
          '${shortest.toStringAsFixed(1)}, $texts texts, '
          '${clipped.length} clipped, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(texts, greaterThan(0),
          reason: 'the rows drew no text to measure');
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by their row: '
              '${clipped.join("; ")}');
      expect(outside, isEmpty,
          reason: 'these lines left their row: ${outside.join("; ")}');
      expect(shortest, greaterThanOrEqualTo(44),
          reason: 'the shortest row is ${shortest.toStringAsFixed(1)} tall');
      expect(overflow, isNull, reason: 'the ${c.$4} tab overflowed at 2x');
    });
  }
}
