import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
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
///
/// Added with the Arabic cases: every line in the sheet's own rows - the two
/// make-one rows, the save-current row and each playlist row - needs no more
/// height than the box it has, and stays inside its row. The save-current row is
/// the longest single line in the sheet: it names the playlist it would save.
///
/// Measured at 2x: playlist rows 89 tall with lines 39 and 34 (64 with 20 and 17
/// at 1x), "New playlist from the queue" 94 tall in English where the title wraps
/// to two lines and 55 in Arabic where it does not, "New empty playlist" 55, and
/// the save-current row 55 with its single 39-tall line. Nothing clipped, nothing
/// outside its row.
///
/// The save-current row is not in the sheet until a loaded playlist has drifted
/// from the queue, so the dirty cases restore a playlist id from an injected state
/// store while the queue holds other tracks. That row sits at the top of the
/// scroll, which is why it is measured before the drag: the first version checked
/// it after dragging to the end, found it unbuilt above the viewport, and reported
/// a sheet that was drawing it as missing.
///
/// The header itself is measured too, and it is a guard: a ListTile with the
/// sheet's name and one line under it. Measured at every case, 72 tall at 1x with
/// lines 24 and 17, and 98 at 2x with 48 and 34, in both languages and at 360 wide
/// as well as 900 - nothing squeezed, nothing outside the header. It is measured
/// before the drag to the end for the same reason the save row is: the header is
/// the first thing in the scroll, and after the drag it is above the viewport and
/// no longer built. The first version of this check measured it after the drag and
/// found no header at all at 2x.
///
/// Plant, and it fired: the title in a 20-tall box. The 1x case fails with
/// "Playlists" needs 24.0, has 20.0 and every 2x case with 48.0 against 20.0 - so
/// the header check is one that can fail, not decoration.
///
/// Two plants, both fired. The make-one row's title in a 20-tall box: the 1x case
/// still passes because 20 fits in 20, and every 2x case fails with "needs 78.0,
/// has 20.0" in English and "needs 39.0, has 20.0" in Arabic. The empty-playlist
/// row wrapped in a 30-tall box: all eight cases fail, on a line reported outside
/// its row.
class _MemoryState extends StateStore {
  _MemoryState(this.state) : super(file: null);
  final GxPlayerState state;
  @override
  Future<GxPlayerState> load() async => state;
  @override
  Future<void> save(GxPlayerState s) async {}
}

class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary(this.lib) : super(() async => throw StateError('unused'));
  final GxLibrary lib;
  @override
  Future<GxLibrary> load() async => lib;
  @override
  Future<GxSaveResult> save(GxLibrary l) async => GxSaveResult.saved;
}

/// [dirty] restores a saved playlist id while the queue holds other tracks, which
/// is what makes the save-current row appear: it is not in the sheet until a
/// loaded playlist has drifted from the queue.
Future<void> openSheet(WidgetTester tester, Size size, double scale, GxLang lang,
    {bool dirty = false}) async {
  GxL10n.lang = lang;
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
        persist: dirty,
        stateStore: dirty
            ? _MemoryState(GxPlayerState()
              ..playlistId = 'p0'
              ..lang = lang)
            : null,
        libraryStore: dirty ? _MemoryLibrary(lib) : null,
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
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en, false),
    (const Size(420, 820), 2.0, GxLang.en, false),
    (const Size(420, 600), 2.0, GxLang.en, false),
    (const Size(420, 820), 2.0, GxLang.ar, false),
    (const Size(420, 600), 2.0, GxLang.ar, false),
    (const Size(900, 620), 2.0, GxLang.ar, false),
    (const Size(420, 820), 2.0, GxLang.ar, true),
    (const Size(420, 600), 2.0, GxLang.ar, true),
    // The floor, where the sheet is 78% of 480 and the header, the chips and the
    // save row are all above the list. Nothing had measured this sheet there.
    (const Size(360, 480), 2.0, GxLang.en, false),
    (const Size(360, 480), 2.0, GxLang.ar, false),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    final what = c.$4 ? ' with a dirty queue' : '';
    testWidgets('the playlists sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang$what', (tester) async {
      await openSheet(tester, c.$1, c.$2, c.$3, dirty: c.$4);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      if (c.$3 == GxLang.ar) {
        // Read the direction inside the sheet: the BottomSheet widget itself
        // sits above the builder that supplies it and reports the page default.
        expect(
            Directionality.of(
                tester.element(find.byKey(const ValueKey('new-empty')))),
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
          '${c.$2}x $lang$what: sheet ${sheet.top.toStringAsFixed(0)}..'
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

      // The header itself: a ListTile with the sheet's name and one line under
      // it. A ListTile's height comes from its density and its content, and at 2x
      // in Arabic the line under the name is longer than the English one - this is
      // the shape that clips when the content outgrows the tile, and the rows
      // below it were measured while it was not.
      final header = find
          .ancestor(
              of: find.text(tr('Playlists')), matching: find.byType(ListTile))
          .first;
      final headerRect = tester.getRect(header);
      final headerLines = <String>[];
      final headerSqueezed = <String>[];
      final headerEscaped = <String>[];
      for (final e in find
          .descendant(of: header, matching: find.byType(Text))
          .evaluate()) {
        final w = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        headerLines.add(r.height.toStringAsFixed(0));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          headerSqueezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, '
              'has ${rb.size.height.toStringAsFixed(1)}');
        }
        if (r.top < headerRect.top - 0.5 || r.bottom > headerRect.bottom + 0.5) {
          headerEscaped.add('"${w.data}" ${r.top.toStringAsFixed(1)}..'
              '${r.bottom.toStringAsFixed(1)} in a header '
              '${headerRect.top.toStringAsFixed(1)}..'
              '${headerRect.bottom.toStringAsFixed(1)}');
        }
      }
      // ignore: avoid_print
      print('header ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
          '$lang$what: ${headerRect.height.toStringAsFixed(0)} tall '
          '[${headerLines.join("/")}], ${headerSqueezed.length} squeezed, '
          '${headerEscaped.length} escaped');
      expect(headerSqueezed, isEmpty,
          reason: 'the sheet header is cut at ${c.$2}x in $lang: '
              '${headerSqueezed.join("; ")}');
      expect(headerEscaped, isEmpty,
          reason: 'a header line sits outside the header: '
              '${headerEscaped.join("; ")}');

      // The save-current row sits at the top of the scroll, so it has to be
      // measured before the drag to the end: afterwards it is above the
      // viewport and no longer built. That is how the first version of this
      // check reported it missing on a sheet that was drawing it.
      final saveRow = find.byKey(const ValueKey('save-current'));
      if (c.$4) {
        expect(saveRow, findsOneWidget,
            reason: 'the queue drifted from the loaded playlist and the sheet '
                'did not offer to save it');
        final rowRect = tester.getRect(saveRow);
        final lines = <String>[];
        for (final e in find
            .descendant(of: saveRow, matching: find.byType(Text))
            .evaluate()) {
          final w = e.widget as Text;
          final rb = tester.renderObject<RenderBox>(find.byWidget(w));
          final r = tester.getRect(find.byWidget(w));
          lines.add(r.height.toStringAsFixed(0));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          expect(need, lessThanOrEqualTo(rb.size.height + 0.5),
              reason: 'save-current: "${w.data}" needs '
                  '${need.toStringAsFixed(1)}, has '
                  '${rb.size.height.toStringAsFixed(1)}');
          expect(r.top, greaterThanOrEqualTo(rowRect.top - 0.5),
              reason: 'save-current: a line starts above its row');
          expect(r.bottom, lessThanOrEqualTo(rowRect.bottom + 0.5),
              reason: 'save-current: a line ends below its row');
        }
        // ignore: avoid_print
        print('save-current ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
            '${c.$2}x $lang: ${rowRect.height.toStringAsFixed(0)} tall '
            '[${lines.join("/")}]');
      } else {
        expect(saveRow, findsNothing,
            reason: 'the save row is drawn with nothing to save');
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

      // Every line in the sheet's own rows: no more height than it has, and
      // inside the row it belongs to. The playlist rows are built lazily, so
      // this measures the ones that exist after the drag above.
      final squeezed = <String>[];
      final escaped = <String>[];
      final rowHeights = <String>[];
      var rowsMeasured = 0;
      for (var i = 0; i < 6; i++) {
        final row = find.byKey(ValueKey('pl-p$i'));
        if (row.evaluate().isEmpty) continue;
        rowsMeasured++;
        final rowRect = tester.getRect(row);
        final lines = <String>[];
        for (final e in find
            .descendant(of: row, matching: find.byType(Text))
            .evaluate()) {
          final w = e.widget as Text;
          final rb = tester.renderObject<RenderBox>(find.byWidget(w));
          final r = tester.getRect(find.byWidget(w));
          lines.add(r.height.toStringAsFixed(0));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          if (need > rb.size.height + 0.5) {
            squeezed.add('pl-p$i: "${w.data}" needs ${need.toStringAsFixed(1)}, '
                'has ${rb.size.height.toStringAsFixed(1)}');
          }
          if (r.top < rowRect.top - 0.5 || r.bottom > rowRect.bottom + 0.5) {
            escaped.add('pl-p$i: "${w.data}" ${r.top.toStringAsFixed(1)}..'
                '${r.bottom.toStringAsFixed(1)} in a row '
                '${rowRect.top.toStringAsFixed(1)}..'
                '${rowRect.bottom.toStringAsFixed(1)}');
          }
        }
        rowHeights.add('pl-p$i ${rowRect.height.toStringAsFixed(0)} '
            '[${lines.join("/")}]');
      }
      for (final k in const ['new-from-queue', 'new-empty']) {
        final row = find.byKey(ValueKey(k));
        if (row.evaluate().isEmpty) continue;
        rowsMeasured++;
        final rowRect = tester.getRect(row);
        final lines = <String>[];
        for (final e in find
            .descendant(of: row, matching: find.byType(Text))
            .evaluate()) {
          final w = e.widget as Text;
          final rb = tester.renderObject<RenderBox>(find.byWidget(w));
          final r = tester.getRect(find.byWidget(w));
          lines.add(r.height.toStringAsFixed(0));
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          if (need > rb.size.height + 0.5) {
            squeezed.add('$k: "${w.data}" needs ${need.toStringAsFixed(1)}, '
                'has ${rb.size.height.toStringAsFixed(1)}');
          }
          if (r.top < rowRect.top - 0.5 || r.bottom > rowRect.bottom + 0.5) {
            escaped.add('$k: "${w.data}" ${r.top.toStringAsFixed(1)}..'
                '${r.bottom.toStringAsFixed(1)} in a row '
                '${rowRect.top.toStringAsFixed(1)}..'
                '${rowRect.bottom.toStringAsFixed(1)}');
          }
        }
        rowHeights.add('$k ${rowRect.height.toStringAsFixed(0)} '
            '[${lines.join("/")}]');
      }
      // ignore: avoid_print
      print('rows ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
          '$lang$what: ${rowHeights.join(", ")}');

      // The two make-one rows are outside the scroll and always drawn, so a
      // sheet that drew neither is measuring nothing.
      expect(find.byKey(const ValueKey('new-from-queue')), findsOneWidget);
      expect(find.byKey(const ValueKey('new-empty')), findsOneWidget);
      expect(rowsMeasured, greaterThanOrEqualTo(3),
          reason: 'only $rowsMeasured rows were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
      expect(escaped, isEmpty,
          reason: 'these lines sit outside their row: ${escaped.join("; ")}');
    });
  }
}
