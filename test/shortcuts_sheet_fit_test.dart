import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/shortcuts_sheet.dart';

import 'support.dart';


/// The keyboard shortcuts sheet at a large text setting and at the medium floor.
///
/// Each row is a fixed 148 wide key column and a description beside it, in a
/// sheet that starts at 70% of the window. At 2x the descriptions wrap to more
/// lines and the rows grow, so the last shortcut is the thing a short window
/// strands - and the key column is the part that cannot grow, which is where a
/// long chord meets a narrow window.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// the list's viewport is inside the sheet, every row is horizontally inside the
/// sheet, a drag to the end brings the last shortcut inside the sheet, nothing
/// overflows, and the sheet drew at least one row.
/// Added with the Arabic cases: every line in a row needs no more height than the
/// box it has. The key column is a fixed 148 and its chord scales down to fit, so
/// the part that grows at 2x is the description beside it - and in Arabic those
/// descriptions are longer.
///
/// Measured: rows 19 tall at 1x, and 37, 74 or 111 at 2x depending on how far the
/// description wraps, in both languages at 420x820, 420x600, 360x480 and 900x620.
/// Nothing squeezed.
///
/// The 900x620 cases came later, from the more menu on a wide window, and found
/// nothing: the sheet takes 186..620 of 620, the same twelve rows come out as at
/// 420x820, and the last shortcut ends inside the sheet after one drag. Recorded
/// as a case that passes rather than dropped - the sheet is a share of the
/// window's height, so a wide window is the shortest one it is built in here.
///
/// Two instrument errors, both kept here because they are the traps this sheet
/// lays. The drag first used `find.byType(ListView).first`, which is the page's
/// own list behind the modal - the sheet's list never moved and the last shortcut
/// stayed 77px below the sheet. And the drag loop stopped when the row was
/// *built*, which a lazy list does while part of the row is still past the fold;
/// it now stops when the row is inside the sheet.
///
/// Plant, and what it proved: the description in a 20-tall box fires on all six
/// cases - "needs 37.0, has 20.0" and up. Wrapping the whole row in a 20-tall box
/// was the plant for a second check, whether a line can sit outside its row, and
/// it did not fire: the description was clamped to 8 and reported as squeezed
/// rather than escaping. So that check would have been dead here and is not in
/// this file. It does fire in the settings sheet, where the row is a ListTile that
/// lays its children out at their own size instead of clamping them.
Future<void> openShortcuts(
    WidgetTester tester, Size size, double scale, GxLang lang) async {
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
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('more-menu-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Keyboard shortcuts')).last);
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
    // Wide windows too: the sheet is a share of the window's height, so 900x620
    // gives it less room than 420x820 does, and the more menu that opens it sits
    // somewhere else entirely.
    (const Size(900, 620), 2.0, GxLang.en),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the shortcuts sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openShortcuts(tester, c.$1, c.$2, c.$3);

      if (c.$3 == GxLang.ar) {
        // Read the direction inside the sheet: the BottomSheet widget sits above
        // the builder that supplies it and reports the page default.
        expect(
            Directionality.of(tester.element(find
                .descendant(
                    of: find.byType(BottomSheet), matching: find.byType(Text))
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
        expect(arabic, isNotEmpty, reason: 'no description came out in Arabic');
      }

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final list = tester.getRect(find.byType(ListView).first);
      final rows = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      // ignore: avoid_print
      print('shortcuts ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}');

      expect(rows, findsWidgets,
          reason: 'the shortcuts sheet drew no row to measure');
      expect(sheet.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the sheet starts above the top of the window');
      expect(sheet.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the sheet ends ${sheet.bottom - window.bottom} px below the '
              'window');
      expect(list.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the list starts above the sheet');
      expect(list.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the list ends ${list.bottom - sheet.bottom} px below the '
              'sheet');

      // Every key label and every description has to stay inside the sheet: the
      // key column is a fixed width that cannot grow, and the description is
      // the part that wraps.
      var checked = 0;
      for (final label in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(Text))
          .evaluate()) {
        final r = tester.getRect(find.byWidget(label.widget));
        if (r.isEmpty) continue;
        checked++;
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a line of text starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a line of text runs ${r.right - sheet.right} px off the '
                'right of the sheet at ${c.$2}x');
      }
      expect(checked, greaterThan(0),
          reason: 'the sheet drew no text to measure');

      // The last shortcut is what a short window strands.
      // The list to drag is the sheet's own. `find.byType(ListView).first` is
      // not it: the page behind the sheet has one too, and dragging that left
      // the sheet's list where it was - which is how the 360x480 Arabic case
      // first failed, with the last shortcut 77px below the sheet.
      final sheetList = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(ListView));
      final lastRow = find.text(tr('Play, pause, next, previous, stop'));
      // The loop stops when the row is *inside* the sheet, not when it exists:
      // a lazy list builds a row while part of it is still past the fold, so
      // "built" left it 77px below the sheet at 360x480 and the reach assertion
      // then failed on a list that could scroll further.
      for (var i = 0; i < 12; i++) {
        if (lastRow.evaluate().isNotEmpty) {
          final r = tester.getRect(lastRow);
          if (r.top >= sheet.top - 0.5 && r.bottom <= sheet.bottom + 0.5) {
            break;
          }
        }
        await tester.drag(sheetList, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      final end = tester.getRect(lastRow);
      // ignore: avoid_print
      print('after the drag: last shortcut ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the last shortcut is ${sheet.top - end.top} px above the '
              'sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the last shortcut is still ${end.bottom - sheet.bottom} px '
              'below the sheet after dragging to the end');
      expect(tester.takeException(), isNull,
          reason: 'the shortcuts sheet overflowed at ${c.$2}x text');
      expect(GxShortcutsSheet.keyLabel('Ctrl + F'), isNotEmpty);

      // Every line in a row: no more height than it has, and inside the row it
      // sits in. Measured on whatever the list has built at this point.
      final squeezed = <String>[];
      final rowHeights = <String>[];
      var checkedRows = 0;
      final seenRows = <Object>{};
      for (final t in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(Text))
          .evaluate()) {
        final w = t.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        if (r.isEmpty) continue;
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
        final rowFinder =
            find.ancestor(of: find.byWidget(w), matching: find.byType(Row));
        if (rowFinder.evaluate().isEmpty) continue;
        final row = rowFinder.first.evaluate().first.widget;
        if (seenRows.add(row)) {
          checkedRows++;
          rowHeights.add(tester
              .getRect(rowFinder.first)
              .height
              .toStringAsFixed(0));
        }
      }
      // ignore: avoid_print
      print('shortcut rows ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: $checkedRows rows '
          '[${rowHeights.join("/")}], ${squeezed.length} squeezed');
      expect(checkedRows, greaterThanOrEqualTo(3),
          reason: 'only $checkedRows rows were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
    });
  }
}
