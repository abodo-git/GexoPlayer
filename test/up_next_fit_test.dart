import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The up-next sheet at a large text setting and at the window's floor.
///
/// test/text_scale_test.dart measures this sheet's rows left and right at 2x on
/// a roomy window. What it does not measure is whether the sheet is inside the
/// window, whether its list has a viewport at all, and whether the rows it cuts
/// off at the fold can be reached - which is where a sheet that hugs its content
/// goes wrong on a short window.
///
/// Threshold, named first: at each case the sheet's own frame is inside the
/// window, its list's viewport is inside the sheet, every row and control is
/// horizontally inside the sheet, a drag to the end leaves every row inside the
/// sheet, nothing overflows, and the number of rows measured is above zero.
///
/// A row cut by the fold is not a failure on its own - the list scrolls - which
/// is why the reach step is the assertion and the row's position is only
/// printed. Measured at 360x480 with 2x text: rows at 301..387, 387..473 and
/// 473..528 in a viewport of 301..480, so the last row is 48px past the fold and
/// the drag is what brings it back.
/// Added with the Arabic cases: every line inside a queue row needs no more
/// height than the box it has, and stays inside the row it belongs to. A queue row
/// is a number, a title, an artist and a duration, and at 2x in Arabic the number
/// is the part with nowhere to go.
///
/// The finding: the row's index was a monospace "2." in a fixed 22px slot, and at
/// 2x the doubled digits are wider than the slot, so the number wrapped and the
/// box cut its second line - measured as needing 70 against 48 given, in all three
/// 2x cases and in both languages. It is now a single line that scales down to the
/// slot, which keeps the slot's width and the titles lined up. The same wrap was in
/// the queue list's own rows and is fixed there too.
///
/// Measured after the fix: rows 64 tall at 1x with lines 17/20/16/16, and 86 at 2x
/// with lines 26/39/31/32, in English and Arabic at 420x820, 360x480 and 900x620.
/// Nothing clipped, nothing outside its row. The 2x rendering was checked in a
/// screenshot as well as in numbers: every index reads on one line with its full
/// stop.
///
/// Plant: the fix removed, which was the first run of these cases - all six fail
/// with "needs 70.0, has 48.0".
Future<void> openSheet(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final e = AudioEngine(
    backend: FakeBackend(),
    onChanged: () {},
    checkFiles: false,
  );
  e.playlist.add(demoTracks());
  // The scaler goes above the app, not inside its home: a modal is built by the
  // navigator, which sits above the home widget, so a MediaQuery under the app
  // never reaches the sheet. That is how this file first measured a 1x sheet at
  // 2x and found nothing.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(const Duration(seconds: 30)),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('np-up-next')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the up-next sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openSheet(tester, c.$1, c.$2, c.$3);

      if (c.$3 == GxLang.ar) {
        // Read the direction inside the sheet, on a row: the BottomSheet widget
        // itself sits above the builder that supplies the direction.
        expect(
            Directionality.of(tester.element(
                find.descendant(
                    of: find.byType(BottomSheet),
                    matching: find.byType(ListTile)).first)),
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

      // The scale has to have arrived on the sheet itself, not only on the page
      // under it: the sheet is the thing being measured.
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final rows = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      final buttons = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
            (w) => w is GxIconButton || w is IconButton || w is TextButton || w is FilledButton),
      );
      final list = tester.getRect(find.byType(ListView).first);

      List<double> rowBottoms() => [
            for (final e in rows.evaluate())
              tester.getRect(find.byWidget(e.widget)).bottom,
          ];
      List<double> rowTops() => [
            for (final e in rows.evaluate())
              tester.getRect(find.byWidget(e.widget)).top,
          ];

      final before = rowBottoms();
      final cut = before.where((b) => b > sheet.bottom + 0.5).length;
      // ignore: avoid_print
      print('up-next ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}, '
          '${before.length} rows (${rowTops().map((t) => t.toStringAsFixed(0)).join(",")}), '
          '$cut past the fold, ${buttons.evaluate().length} buttons');

      expect(before, isNotEmpty,
          reason: 'the up-next sheet drew no row to measure');
      expect(sheet.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the sheet starts above the top of the window');
      expect(sheet.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the sheet ends ${sheet.bottom - window.bottom} px below the '
              'window');
      expect(list.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the list starts above the sheet');
      expect(list.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the list ends ${list.bottom - sheet.bottom} px below the '
              'sheet, so the rows under it are clipped by the sheet and cannot '
              'be scrolled to');

      for (final e in rows.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a row starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a row runs ${r.right - sheet.right} px off the right of '
                'the sheet');
      }
      for (final e in buttons.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.top, greaterThanOrEqualTo(sheet.top - 0.5),
            reason: 'a button starts above the sheet');
        expect(r.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
            reason: 'a button ends ${r.bottom - sheet.bottom} px below the '
                'sheet');
      }

      // The rows the fold cut have to be reachable: drag the list to its end
      // and every row must be inside the sheet.
      if (cut > 0) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -400));
        await tester.pumpAndSettle();
        final after = rowBottoms();
        // ignore: avoid_print
        print('after the drag: ${after.map((b) => b.toStringAsFixed(0)).join(",")}');
        for (final b in after) {
          expect(b, lessThanOrEqualTo(sheet.bottom + 0.5),
              reason: 'a row is still ${b - sheet.bottom} px below the sheet '
                  'after dragging the list to its end');
        }
      }

      expect(tester.takeException(), isNull,
          reason: 'the up-next sheet overflowed at ${c.$2}x text');

      // Every line in every queue row: no more height than it has, and inside the
      // row it belongs to. Measured before the drag above can scroll rows away,
      // which is why this runs on whatever is built at this point.
      final squeezed = <String>[];
      final escaped = <String>[];
      final rowHeights = <String>[];
      var measured = 0;
      for (final e in rows.evaluate()) {
        measured++;
        final rowRect = tester.getRect(find.byWidget(e.widget));
        final lines = <String>[];
        for (final t in find
            .descendant(of: find.byWidget(e.widget), matching: find.byType(Text))
            .evaluate()) {
          final w = t.widget as Text;
          final rb = tester.renderObject<RenderBox>(find.byWidget(w));
          final r = tester.getRect(find.byWidget(w));
          lines.add(r.height.toStringAsFixed(0));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          if (need > rb.size.height + 0.5) {
            squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
                '${rb.size.height.toStringAsFixed(1)}');
          }
          if (r.top < rowRect.top - 0.5 || r.bottom > rowRect.bottom + 0.5) {
            escaped.add('"${w.data}" ${r.top.toStringAsFixed(1)}..'
                '${r.bottom.toStringAsFixed(1)} in a row '
                '${rowRect.top.toStringAsFixed(1)}..'
                '${rowRect.bottom.toStringAsFixed(1)}');
          }
        }
        rowHeights.add('${rowRect.height.toStringAsFixed(0)}'
            '[${lines.join("/")}]');
      }
      // ignore: avoid_print
      print('up-next rows ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: ${rowHeights.join(", ")}');
      expect(measured, greaterThanOrEqualTo(3),
          reason: 'only $measured rows were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
      expect(escaped, isEmpty,
          reason: 'these lines sit outside their row: ${escaped.join("; ")}');
    });
  }
}
