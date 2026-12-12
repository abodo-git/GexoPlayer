import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The playlist picker at a large text setting and at the floor.
///
/// The sheet is capped at 62% of the window with a pinned header, a filter field
/// and then one row per playlist. At 2x the rows are twice as tall and the cap is
/// the same, so twelve playlists are where the list either scrolls or strands its
/// last row - and the filter field is the control that must not be pushed out by
/// the list above it.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// the list's viewport is inside the sheet, the filter field and every row are
/// horizontally inside it, a fixed run of drags brings the last playlist inside
/// the sheet, nothing overflows, and the sheet drew rows.
GxLibrary pickerLib() {
  final l = GxLibrary();
  l.entries['/m/a/1.mp3'] = GxEntry('/m/a/1.mp3', 'Blue Hour')
    ..durationMs = 221000;
  // Zero-padded names so the sheet's own sort order - it lists by name - puts
  // p12 last. Unpadded, 'قائمة 12' sorts fourth and the row this test calls the
  // last one is not the last one on screen.
  for (var i = 1; i <= 12; i++) {
    final n = i.toString().padLeft(2, '0');
    l.createPlaylist('قائمة $n', paths: const ['/m/a/1.mp3'], id: 'p$i');
  }
  return l;
}

Future<void> openPicker(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = pickerLib();
  final engine = AudioEngine(
    backend: FakeBackend(),
    onChanged: () {},
    checkFiles: false,
  );
  engine.playlist.add(demoTracks(
    cover: File('test/fixtures/cover.png').readAsBytesSync(),
  ));
  // The scaler above the app: the sheet is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: NowPlayingPage(
        engine: engine,
        changes: ValueNotifier(0),
        position: ValueNotifier(const Duration(seconds: 30)),
        duration: ValueNotifier(const Duration(minutes: 3)),
        palette: modernPalette,
        library: lib,
        onLibraryChanged: () {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('np-add-to-playlist')));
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
    testWidgets('the playlist picker fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openPicker(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final list = tester.getRect(find.byType(ListView).last);
      final field = tester.getRect(find.byType(TextField).first);
      final rows = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      // ignore: avoid_print
      print('picker ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}, '
          'field ${field.top.toStringAsFixed(0)}..${field.bottom.toStringAsFixed(0)}, '
          '${rows.evaluate().length} rows');

      expect(rows, findsWidgets, reason: 'the picker drew no row to measure');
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
      expect(field.left, greaterThanOrEqualTo(sheet.left - 0.5),
          reason: 'the filter field starts off the left of the sheet');
      expect(field.right, lessThanOrEqualTo(sheet.right + 0.5),
          reason: 'the filter field runs ${field.right - sheet.right} px off the '
              'right of the sheet at ${c.$2}x');
      expect(field.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the filter field starts above the sheet');

      for (final e in rows.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a row starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a row runs ${r.right - sheet.right} px off the right of the '
                'sheet at ${c.$2}x');
      }

      // The twelfth playlist is what a short window strands. A fixed run of
      // drags, then measure: a list builds a row as soon as part of it is
      // visible, so stopping at "it exists" would leave it half below the fold.
      final last = find.byKey(const ValueKey('pick-p12'));
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last playlist never came into the list at ${c.$2}x: the '
              'list cannot be scrolled to it');
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: last playlist ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the last playlist is ${sheet.top - end.top} px above the '
              'sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the last playlist is still ${end.bottom - sheet.bottom} px '
              'below the sheet after dragging the list to its end');
      expect(tester.takeException(), isNull,
          reason: 'the playlist picker overflowed at ${c.$2}x text');
    });
  }
}
