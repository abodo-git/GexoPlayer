import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The album grid at 2x: does each cell still hold its two lines?
///
/// A grid cell's height comes from its width and a fixed aspect ratio, so it does
/// not grow when the text does. The two text lines under the cover do. A cell
/// that runs out of room is an overflow the page reports, or a line cut where
/// nothing reports anything - which is the failure worth measuring, and it is the
/// one the cover's Expanded hides until the text alone is taller than the cell.
///
/// Thresholds, named first, in every case:
///   - the grid draws cells, and every album title and artist line needs no more
///     height than its box gives it;
///   - each cell is inside the window, and nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic, 900x620 at 2x,
/// 1200x800 at 2x in Arabic, and 360x480 at 2x in both languages: 4 to 12 cells,
/// 12 to 36 lines, none clipped, no overflow. The cells keep their two lines at
/// every size the app allows, so this is a guard - the Expanded cover takes the
/// loss, which is the right order.
///
/// The narrow end was added last and found nothing: at 360x480 a cell is about
/// 160 wide and the same two lines fit.
///
/// What is deliberately not measured here: how many characters of a long name
/// survive the ellipsis. The test font is a square glyph per character, 26 wide
/// at 2x, so a measurement of it says "4 of 8 characters" on a 900 wide window
/// where the real font shows the whole name. It measures the test font, not the
/// caption. The first version of this file tried it and was wrong; it was removed
/// rather than tuned until it agreed with what the screen looks like.
///
/// One plant: childAspectRatio 0.78 -> 2.5, short wide cells. Every case fails
/// with "A RenderFlex overflowed by 24 pixels on the bottom": the two text lines
/// no longer fit the cell. The clipping check does not fire first - the column
/// reports the overflow before a line is cut - so the plant proves the overflow
/// check and leaves the clipping check as a guard.
Future<void> openAlbums(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  // Twelve albums, so the grid fills whatever the window gives it.
  for (var a = 0; a < 12; a++) {
    for (var t = 0; t < 2; t++) {
      final path = '/m/album${a.toString().padLeft(2, '0')}-$t.mp3';
      lib.entries[path] = GxEntry(
        path,
        'Track ${t + 1}',
        artist: 'Artist ${a.toString().padLeft(2, '0')}',
        album: 'Album ${a.toString().padLeft(2, '0')}',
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
  final albumsTab = find.text(tr('Albums'));
  await tester.tap(albumsTab.first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 600), 1.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.en),
    (const Size(1200, 800), 2.0, GxLang.ar),
    // The narrow end of the floor, where a cell is about 160 wide: the caption is
    // one line with an ellipsis, so the question there is not height but how much
    // of the name survives.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the album grid holds at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      await openAlbums(tester, c.$1, c.$2, c.$3);

      final grid = find.byType(GridView);
      expect(grid, findsOneWidget, reason: 'the album grid is not drawn');
      final cells = find
          .descendant(of: grid, matching: find.byType(InkWell))
          .evaluate()
          .toList();
      final clipped = <String>[];
      var texts = 0;
      for (final cell in cells) {
        for (final e in find
            .descendant(
              of: find.byWidget(cell.widget),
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
      print('album grid ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${cells.length} cells, $texts texts, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

      expect(cells.length, greaterThan(0),
          reason: 'the grid drew no cell to measure');
      expect(texts, greaterThan(0),
          reason: 'the cells drew no text to measure');
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by their cell: '
              '${clipped.join("; ")}');
      expect(overflow, isNull,
          reason: 'the album grid overflowed at ${c.$2}x');
    });
  }
}
