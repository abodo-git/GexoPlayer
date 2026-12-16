import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The Artists tab's rows at 2x, in both languages.
///
/// A different tile from the track row: a circle avatar, a name and a subtitle
/// that is two counts joined by a separator. At 2x the name and the counts double
/// and the row has to grow with them; the subtitle is the line most likely to be
/// cut, because it is small text in a dense tile and nothing in the row reports an
/// overflow when a line is simply given less height than it needs.
///
/// Thresholds, named first, in every case:
///   - the rows are drawn, and every name and subtitle needs no more height than
///     its box gives it;
///   - each row is at least 44 tall;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic, and 900x620 at 2x in
/// Arabic: six rows, 64 tall at 1x and 89 to 90 at 2x, eighteen lines, none
/// clipped. The rows follow their text, so this is a guard.
///
/// Then the floor, 360x480 at 2x in both languages: five rows on screen, 89 in
/// English and 90 in Arabic, none clipped, no overflow - the same row at 60
/// narrower does not wrap its subtitle into a taller box, because the counts are
/// short. Five rows on screen is not five rows in the list, so the last artist
/// has to be reachable: the list scrolls and the sixth row comes fully into the
/// window in both languages. Nothing found at the floor.
///
/// The reach check has its own trap, and it caught me first: a lazy list builds
/// a row as soon as part of it is visible, so "the row exists" fails a case whose
/// row is still half below the fold. The loop drags until the row is fully inside
/// the window and only then decides.
///
/// Two plants, both confirmed to fail: the subtitle's line height at 0.4 (see
/// below), and the artists list given NeverScrollableScrollPhysics, which fails
/// three cases - the last artist is not reachable at 360x480 in either language,
/// and at 420x600 in Arabic the sixth row stops one pixel below the window.
///
/// One plant, and what it taught: the subtitle's line height set to 0.4. The rows
/// drop from 89 to 65 and nothing is reported as clipped - and that is the
/// honest result, not a pass. getMaxIntrinsicHeight measures the text with the
/// same style, so a line box smaller than the glyphs shrinks both sides of the
/// comparison and the check cannot see it. What this file therefore guarantees is
/// that a row's box follows the text it holds, not that the text's own line
/// height is honest. The row-height assertion is the one the plant moved; the
/// clipping check guards against a fixed-height wrapper.
Future<void> openArtists(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (var a = 0; a < 6; a++) {
    for (var t = 0; t < 3; t++) {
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
  final tab = find.text(tr('Artists')).first;
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 600), 1.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
    // The floor. The row is the same shape but 60 narrower than the narrowest
    // case above, and the subtitle is two counts joined by a separator - the
    // line that has to wrap, or be cut, when the width runs out.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the artist rows hold their text at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}',
        (tester) async {
      await openArtists(tester, c.$1, c.$2, c.$3);

      final rows = find.byType(ListTile).evaluate().toList();
      expect(rows, isNotEmpty, reason: 'the Artists tab drew no row');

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
      print('artists ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${rows.length} rows, shortest '
          '${shortest.toStringAsFixed(1)}, $texts texts, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

      expect(texts, greaterThan(0),
          reason: 'the rows drew no text to measure');
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by their row: '
              '${clipped.join("; ")}');
      expect(shortest, greaterThanOrEqualTo(44),
          reason: 'the shortest row is ${shortest.toStringAsFixed(1)} tall, '
              'under the 44 a thumb target needs');
      expect(overflow, isNull, reason: 'the Artists tab overflowed at 2x');

      // Rows that fit are not the same as rows that are reachable: at the floor
      // only part of the list is on screen, and the rest is only there if the
      // list itself scrolls. Drag it the way a thumb would and look for the last
      // artist, then check it is inside the window rather than off the bottom.
      // A lazy list builds a row as soon as part of it is visible, so "the row
      // exists" is not "the row is reachable": drag until it is fully inside the
      // window, and only then say whether it is.
      final last = find.text('Artist 05');
      for (var i = 0; i < 12; i++) {
        if (last.evaluate().isNotEmpty &&
            tester.getRect(last).bottom <= c.$1.height + 0.5) {
          break;
        }
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last artist is not reachable at '
              '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
              '${c.$3.name}');
      final lastRect = tester.getRect(last);
      // ignore: avoid_print
      print('  last artist at ${lastRect.top.toStringAsFixed(0)}..'
          '${lastRect.bottom.toStringAsFixed(0)} in a '
          '${c.$1.height.toInt()}-tall window');
      expect(lastRect.bottom, lessThanOrEqualTo(c.$1.height + 0.5),
          reason: 'the last artist is below the window');
      expect(lastRect.top, greaterThanOrEqualTo(-0.5),
          reason: 'the last artist is above the window');
    });
  }
}
