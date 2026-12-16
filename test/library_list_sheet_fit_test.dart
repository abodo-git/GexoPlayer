import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's album sheet at a large text setting and at the floor.
///
/// Tapping an album opens a sheet capped at 62% of the window's height, with a
/// header and then one row per track. At 2x the rows are twice as tall and the
/// cap is the same, so a twenty-track album is where the list either scrolls or
/// strands its last row.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// the list's viewport is inside the sheet, every row is horizontally inside it,
/// a drag to the end brings the last track inside the sheet, nothing overflows,
/// and the sheet drew rows.
/// Added with the Arabic cases: every line in every row of the sheet - the album
/// header and each track - needs no more height than the box it has. The fixture
/// names are in the case's own language, so an Arabic case that quietly measured
/// English names would fail its guard rather than pass. The drag uses the sheet's
/// own list rather than find.byType(ListView).last, which is a guess about which
/// list is which.
///
/// Measured: the header 72 tall at 1x and 104-106 at 2x with lines 48-49 and
/// 40-41, and each track row 64 at 1x and 89-91 at 2x with lines 39-40, 34-35 and
/// 35. Nothing squeezed, so no defect in this sheet.
///
/// Plant: the header's subtitle in a 20-tall box fails every 2x case with
/// "Gexo Quartet needs 40.0, has 20.0", and the 1x case still passes.
GxLibrary albumLib(GxLang lang) {
  final ar = lang == GxLang.ar;
  final l = GxLibrary();
  for (var i = 1; i <= 20; i++) {
    final n = i.toString().padLeft(2, '0');
    l.entries['/m/a/$n.mp3'] = GxEntry(
        '/m/a/$n.mp3', ar ? 'أغنية $n' : 'Song $n',
        artist: ar ? 'رباعي جيكسو' : 'Gexo Quartet',
        album: ar ? 'قصائد النغمة' : 'Tone Poems',
        trackNumber: i)
      ..durationMs = 180000;
  }
  return l;
}

Future<void> openAlbum(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  // The scaler above the app: the sheet is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: albumLib(lang),
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(lang == GxLang.ar ? 'قصائد النغمة' : 'Tone Poems')
      .first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
    // The sheet on a window that is SHORT at a width the sheet was never measured
    // at, and the floor in English, which had only the Arabic case: 420x480 and
    // 360x480 at 2x. The order on this surface is that the sheet's own header and
    // its list share the height and the list is the part that scrolls, so the one
    // thing that must not happen is a list with no whole row in it.
    //
    // Measured at 420x480 at 2x: sheet 134..480, list 388..480 - 92 tall against
    // an 89-tall row, so exactly one whole row; at 360x480 the same. Nothing
    // found, and the sheet's header keeps its place at both.
    (const Size(420, 480), 2.0, GxLang.en),
    (const Size(420, 480), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.en),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the album sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openAlbum(tester, c.$1, c.$2, c.$3);

      if (c.$3 == GxLang.ar) {
        // Read the direction inside the sheet, on a row: the BottomSheet widget
        // sits above the builder that supplies the direction.
        expect(
            Directionality.of(tester.element(find
                .descendant(
                    of: find.byType(BottomSheet),
                    matching: find.byType(ListTile))
                .first)),
            TextDirection.rtl,
            reason: 'the sheet is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(
                of: find.byType(BottomSheet), matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'no row came out in Arabic');
      }

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final list = tester.getRect(find.byType(ListView).last);
      final rows = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      // ignore: avoid_print
      print('album sheet ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}, '
          '${rows.evaluate().length} rows');

      expect(rows, findsWidgets,
          reason: 'the album sheet drew no row to measure');
      expect(sheet.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the sheet starts above the top of the window');
      expect(sheet.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the sheet ends ${sheet.bottom - window.bottom} px below the '
              'window');
      expect(list.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the list starts above the sheet');
      expect(list.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the list ends ${list.bottom - sheet.bottom} px below the '
              'sheet, so its rows are clipped and cannot be scrolled to');

      for (final e in rows.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a row starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a row runs ${r.right - sheet.right} px off the right of the '
                'sheet at ${c.$2}x');
      }

      // The last track of twenty is what a short window strands.
      final sheetList = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(ListView));
      final last =
          find.text(c.$3 == GxLang.ar ? 'أغنية 20' : 'Song 20');
      // Drag a fixed number of times rather than until the row exists: the list
      // builds a row as soon as any part of it is visible, so stopping at "it
      // exists" leaves it half below the fold - which is exactly how the first
      // version of this file failed at 2x, with the row built and its bottom
      // 36px past the sheet.
      for (var i = 0; i < 12; i++) {
        await tester.drag(sheetList, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last track never came into the list at ${c.$2}x: the '
              'list cannot be scrolled to it');
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: last track ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the last track is ${sheet.top - end.top} px above the sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the last track is still ${end.bottom - sheet.bottom} px below '
              'the sheet after dragging the list to its end');
      expect(tester.takeException(), isNull,
          reason: 'the album sheet overflowed at ${c.$2}x text');

      // Every line in every row: no more height than it has.
      final squeezed = <String>[];
      final rowHeights = <String>[];
      var checked = 0;
      for (final e in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(ListTile))
          .evaluate()) {
        checked++;
        final rowRect = tester.getRect(find.byWidget(e.widget));
        final lines = <String>[];
        for (final t in find
            .descendant(of: find.byWidget(e.widget), matching: find.byType(Text))
            .evaluate()) {
          final w = t.widget as Text;
          final rb = tester.renderObject<RenderBox>(find.byWidget(w));
          lines.add(tester.getRect(find.byWidget(w)).height.toStringAsFixed(0));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          if (need > rb.size.height + 0.5) {
            squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
                '${rb.size.height.toStringAsFixed(1)}');
          }
        }
        rowHeights.add('${rowRect.height.toStringAsFixed(0)}'
            '[${lines.join("/")}]');
      }
      // ignore: avoid_print
      print('album rows ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: $checked rows [${rowHeights.join(", ")}]');
      // Two, not three: at 360x480 with 2x text the sheet's 62% cap leaves the
      // list 90 tall, which is one track row and part of the next. A higher
      // floor would fail on the smallest window rather than on a defect.
      expect(checked, greaterThanOrEqualTo(2),
          reason: 'only $checked album rows were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
    });
  }
}
