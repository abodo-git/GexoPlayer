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
Future<void> openShortcuts(
    WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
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
    (const Size(420, 820), 1.0),
    (const Size(420, 820), 2.0),
    (const Size(420, 600), 2.0),
  ]) {
    testWidgets('the shortcuts sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openShortcuts(tester, c.$1, c.$2);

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
      final lastRow = find.text(tr('Play, pause, next, previous, stop'));
      for (var i = 0; i < 10 && lastRow.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(lastRow, findsOneWidget,
          reason: 'the last shortcut never came into the list at ${c.$2}x');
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
    });
  }
}
