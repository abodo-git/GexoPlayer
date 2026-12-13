import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The library row's own buttons at 2x.
///
/// The queue row had a favourite-shaped defect once already: its actions button
/// measured 44x40 because the dense ListTile around it bounds its trailing to the
/// tile's density-adjusted minimum height. The library row is a different tile
/// with its own density, and its trailing carries a favourite button and a menu -
/// so the same question has to be asked here rather than assumed answered.
///
/// Thresholds, named first, in every case:
///   - the row is drawn, and its favourite button measures at least 44 by 44 as
///     it is drawn;
///   - the row is at least 44 tall, and its title and subtitle need no more
///     height than their boxes give them;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x and 2x and at 900x620 at 2x in Arabic: the row is 64
/// tall at 1x and 89 at 2x, and the favourite button is 44x44 in every case. The
/// library tile is not the queue tile: it carries no visualDensity of its own, so
/// its trailing gets the full 44. This is a guard.
///
/// Two plants, and what each proved:
///   - the queue's old defect aimed at this tile: giving the ListTile
///     VisualDensity.compact. All three cases fail with "the favourite button is
///     40.0x40.0, under the 44 the app declares", which is what makes the
///     difference between the two tiles a measured fact rather than a guess.
///   - the row's subtitle put in a fixed 6-pixel box. All three cases fail with
///     "Artist 00  •  Album 00 needs 34.0, has 6.0" at 2x and "needs 17.0, has
///     6.0" at 1x - the clipping check, on the line a library row is most likely
///     to lose.
Future<void> openLibrary(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (var a = 0; a < 3; a++) {
    for (var t = 0; t < 3; t++) {
      final path = '/m/album${a.toString().padLeft(2, '0')}-$t.mp3';
      lib.entries[path] = GxEntry(
        path,
        'Track ${t + 1}',
        artist: 'Artist ${a.toString().padLeft(2, '0')}',
        album: 'Album ${a.toString().padLeft(2, '0')}',
      )..durationMs = 200000;
      lib.favorites.add(path);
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
  // The favourites tab is the one that lists tracks as rows and carries the
  // heart in its filled state.
  final favTab = find.text(tr('Favorites')).first;
  await tester.ensureVisible(favTab);
  await tester.pumpAndSettle();
  await tester.tap(favTab);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 600), 1.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the library row buttons measure 44 at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}',
        (tester) async {
      await openLibrary(tester, c.$1, c.$2, c.$3);

      // The favourites tab lists the same tracks with the heart filled in, which
      // is the row that carries the button in both states.
      final row = find
          .ancestor(
            of: find.text('Track 1'),
            matching: find.byType(ListTile),
          )
          .first;
      final rowRect = tester.getRect(row);
      final button = find
          .descendant(
            of: row,
            matching: find.byWidgetPredicate((w) =>
                w is GxIconButton &&
                (w.tooltip == tr('Add favorite') ||
                    w.tooltip == tr('Remove favorite'))),
          )
          .first;
      final buttonRect = tester.getRect(button);
      // The row's own text: a line given less height than it needs is cut with
      // nothing reported, because the row does not overflow - its box is simply
      // too short for the line.
      final clipped = <String>[];
      var texts = 0;
      for (final e in find
          .descendant(of: row, matching: find.byType(Text))
          .evaluate()) {
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        texts++;
        if (need > rb.size.height + 0.5) {
          clipped.add('"${(e.widget as Text).data}" needs '
              '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('library row ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: row ${rowRect.height.toStringAsFixed(1)} tall, '
          'favourite ${buttonRect.width.toStringAsFixed(1)}x'
          '${buttonRect.height.toStringAsFixed(1)}, $texts texts, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

      expect(rowRect.height, greaterThanOrEqualTo(44),
          reason: 'the row is ${rowRect.height} tall');
      expect(buttonRect.width, greaterThanOrEqualTo(43.5),
          reason: 'the favourite button is ${buttonRect.width} wide');
      expect(buttonRect.height, greaterThanOrEqualTo(43.5),
          reason: 'the favourite button is ${buttonRect.height} tall, under the '
              '44 the app declares');
      expect(texts, greaterThan(0),
          reason: 'the row drew no text to measure');
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by their row: '
              '${clipped.join("; ")}');
      expect(overflow, isNull, reason: 'the library page overflowed');
    });
  }
}
