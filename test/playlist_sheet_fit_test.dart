import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The playlists library sheet at a large text setting and at the medium floor.
///
/// The sheet is 78% of the window's height with a scrolling list inside it: a
/// header, the smart chips, the save-current row and then one row per playlist.
/// At 2x those rows are twice as tall and the list is the same box, so the last
/// playlist is the thing a short window strands.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// the list's viewport is inside the sheet, every control is horizontally inside
/// the sheet, a drag to the end brings the last playlist's row inside the sheet,
/// nothing overflows, and the sheet drew at least one row.
Future<void> openSheet(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
  }
  for (var i = 0; i < 6; i++) {
    lib.createPlaylist('قائمة $i', paths: const ['/demo/blue_hour.mp3'], id: 'p$i');
  }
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
        initialLibrary: lib,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('plmenu-library')));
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
    testWidgets('the playlists sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openSheet(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final list = tester.getRect(find.byKey(const ValueKey('sheet-list')));
      final controls = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
            (w) => w is ListTile || w is ActionChip || w is ChoiceChip),
      );
      final count = controls.evaluate().length;
      // ignore: avoid_print
      print('playlists sheet ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}, '
          '$count controls');

      expect(count, greaterThan(0),
          reason: 'the sheet drew no row to measure');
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

      for (final e in controls.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a control starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a control runs ${r.right - sheet.right} px off the right of '
                'the sheet at ${c.$2}x');
      }

      // The last playlist is what a short window strands. The list builds its
      // rows lazily, so at 2x the last one does not exist until the list is
      // scrolled to it - which is the reachability this case is about.
      final last = find.byKey(const ValueKey('pl-p5'));
      for (var i = 0; i < 8 && last.evaluate().isEmpty; i++) {
        await tester.drag(find.byKey(const ValueKey('sheet-list')),
            const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last playlist never came into the list at ${c.$2}x: the '
              'list cannot be scrolled to it');
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: last row ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the last row is ${sheet.top - end.top} px above the sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the last row is still ${end.bottom - sheet.bottom} px below '
              'the sheet after dragging the list to its end');
      expect(tester.takeException(), isNull,
          reason: 'the playlists sheet overflowed at ${c.$2}x text');
    });
  }
}
