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

/// Added with the Arabic cases: every line in a picker row needs no more height
/// than the box it has. Each row is a playlist name and a count under it, and the
/// sheet's cap does not grow with the text, so the rows at 2x are the part that
/// has to give.
///
/// Measured: rows 64-72 tall at 1x with lines 20-24 and 17, and 90-100 at 2x with
/// lines 40-49 and 34-35, in both languages at 420x820 and 420x600. Nothing
/// squeezed.
///
/// The 360x480 case at 2x in Arabic is here because it found a page defect when it
/// was first written: the picker was fine and the now-playing page behind it
/// overflowed its column by four pixels. The cover was already zero and the lyrics
/// band already empty there, so nothing was left to give except the gap under the
/// transport, which now gives when the window cannot pay for it. This case is the
/// one that fails if that gap goes back to a fixed 10.
Future<void> openPicker(WidgetTester tester, Size size, double scale,
    GxLang lang, {double keyboard = 0}) async {
  GxL10n.lang = lang;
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
    data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(scale),
        viewInsets: EdgeInsets.only(bottom: keyboard)),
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
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the playlist picker fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openPicker(tester, c.$1, c.$2, c.$3);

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
      // The list to drag is the sheet's own: the page behind it has a ListView
      // too, and `find.byType(ListView).last` is a guess about which is which.
      final sheetList = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(ListView));
      final last = find.byKey(const ValueKey('pick-p12'));
      for (var i = 0; i < 12; i++) {
        await tester.drag(sheetList, const Offset(0, -300));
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

      // Every line in every picker row: no more height than it has.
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
      print('picker rows ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: $checked rows [${rowHeights.join(", ")}]');
      expect(checked, greaterThanOrEqualTo(3),
          reason: 'only $checked picker rows were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
    });
  }

  // With the keyboard up. This is the one sheet in the app with a text field in
  // it, and a bottom sheet does not move for the keyboard on its own: Material
  // leaves that inset to the sheet's own content. Without the sheet moving, at
  // the floor at 2x the sheet stayed 134..480 of a 480-tall window while the
  // keyboard covered 280..480 - so the filter field, every row and the pinned
  // "New playlist" row were all behind the keyboard, and that row is the only
  // way to make a playlist from here.
  //
  // Measured after the fix, at the floor at 2x with a 200 tall keyboard: the
  // field 146..196, the first row from 202, the pinned row 225..280, and 280 is
  // the keyboard's top edge. Before it: the same field 280..330 and the pinned
  // row 433..472.
  //
  // The page behind is measured here too, because it was the other half of this
  // defect: the now-playing page gave up the keyboard's height to a keyboard
  // that belongs to a sheet above it, and overflowed by 197 px at the floor at
  // 2x. A page with no text field of its own keeps its height now.
  //
  // Plant: the inset taken off the sheet's safe area and the cap taken from the
  // window again. At the floor at 2x the filter field then lands 7.4 px behind
  // the keyboard and the list 224 px behind it, and the cases fail with "the
  // filter field is 7.399999999999977 px behind the keyboard, so what is typed
  // cannot be seen" and "the list ends 224.0 px behind the keyboard".
  for (final c in [
    (const Size(360, 480), 2.0, GxLang.en, 200.0),
    (const Size(360, 480), 2.0, GxLang.ar, 200.0),
    (const Size(420, 820), 2.0, GxLang.en, 280.0),
    (const Size(360, 480), 1.0, GxLang.en, 200.0),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the playlist picker keeps its rows above the keyboard at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text in $lang '
        'with a ${c.$4.toInt()} tall keyboard', (tester) async {
      await openPicker(tester, c.$1, c.$2, c.$3, keyboard: c.$4);

      // The keyboard's top edge: the last row of the window it leaves alone.
      final top = c.$1.height - c.$4;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final field = tester.getRect(find.byType(TextField).first);
      final newRow = tester.getRect(find.byKey(const ValueKey('pick-new')));
      final sheetList = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(ListView));
      final list = tester.getRect(sheetList);
      final rows = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      // ignore: avoid_print
      print('picker with a keyboard ${c.$1.width.toInt()}x'
          '${c.$1.height.toInt()} at ${c.$2}x: keyboard from '
          '${top.toStringAsFixed(0)}, sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)}, field '
          '${field.top.toStringAsFixed(0)}..${field.bottom.toStringAsFixed(0)}, '
          'list ${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}, '
          'pinned row ${newRow.top.toStringAsFixed(0)}..'
          '${newRow.bottom.toStringAsFixed(0)}, ${rows.evaluate().length} rows');

      expect(rows.evaluate(), isNotEmpty,
          reason: 'the picker drew no row with the keyboard up');
      expect(tester.takeException(), isNull,
          reason: 'the picker, or the page behind it, overflowed with the '
              'keyboard up at ${c.$2}x');

      expect(field.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the filter field is ${field.bottom - top} px behind the '
              'keyboard, so what is typed cannot be seen');
      expect(list.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the list ends ${list.bottom - top} px behind the keyboard, '
              'so its rows cannot be read or tapped');
      expect(newRow.top, greaterThanOrEqualTo(0.0),
          reason: 'the pinned row starts ${newRow.top} px above the window');
      expect(newRow.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the New playlist row is ${newRow.bottom - top} px behind the '
              'keyboard, and it is the only way to make a playlist from this '
              'sheet');

      // The last playlist, with the keyboard up: a fixed run of drags, then
      // measure, because a list builds a row as soon as part of it is visible.
      final last = find.byKey(const ValueKey('pick-p12'));
      for (var i = 0; i < 12; i++) {
        await tester.drag(sheetList, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last playlist never came into the list with the keyboard '
              'up at ${c.$2}x');
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: last playlist ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)}, keyboard from '
          '${top.toStringAsFixed(0)}');
      expect(end.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the last playlist is still ${end.bottom - top} px behind the '
              'keyboard after dragging the list to its end');
      // The row's middle, not its box: at the floor at 2x with the keyboard up
      // the list is shorter than one row, so a row is clipped at an edge - and a
      // row whose middle is in the list is a row that can be tapped.
      final mid = (end.top + end.bottom) / 2;
      expect(mid, inInclusiveRange(list.top - 0.5, list.bottom + 0.5),
          reason: 'the last playlist\'s middle is at $mid, outside the list '
              'viewport ${list.top}..${list.bottom}, so it cannot be tapped');
      expect(tester.takeException(), isNull,
          reason: 'dragging the list with the keyboard up overflowed at '
              '${c.$2}x');
    });
  }

  // The ways out, with the keyboard up at the floor. The panel now fills the
  // window there, which means the scrim has no exposed area and a tap outside is
  // not an exit any more: the sheet's own controls are the whole of it. So each
  // one gets a case, in both languages, because a way out that disappears
  // quietly leaves a person holding a full-screen panel.
  //
  // Measured: the close button 44 square (Material's compact density would put
  // it at 40, below the app's own floor for a thumb) and inside the sheet above
  // the keyboard, a drag down closing the sheet, and the system back closing the
  // sheet rather than the page.
  for (final lang in [GxLang.en, GxLang.ar]) {
    final name = lang == GxLang.ar ? 'ar' : 'en';

    testWidgets('the close button leaves the picker with the keyboard up at the '
        'floor in $name', (tester) async {
      await openPicker(tester, const Size(360, 480), 2.0, lang, keyboard: 200);
      const top = 480.0 - 200.0;
      final sheet = tester.getRect(find.byType(BottomSheet));
      // ignore: avoid_print
      print('exits $name: sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of 480, keyboard from $top');
      // The panel fills the window, so the barrier behind it has no exposed
      // area. Said here rather than left to be discovered: tap-outside is not
      // one of the ways out while the keyboard is up.
      expect(sheet.height, greaterThanOrEqualTo(480 - 0.5),
          reason: 'the panel no longer fills the window, so this case is no '
              'longer measuring the state it describes');

      final close = find.byTooltip(tr('Close'));
      expect(close, findsOneWidget, reason: 'the sheet drew no close button');
      // The button's box, not the glyph's: IconButton is a subclass, so byType
      // would find nothing, and the tooltip's own box is the ink inside the
      // target rather than the target - measured 40x36 inside a 48x48 button.
      final button = find.ancestor(
          of: close.first,
          matching: find.byWidgetPredicate((w) => w is IconButton));
      expect(button, findsOneWidget, reason: 'the close icon is not a button');
      final r = tester.getRect(button);
      // ignore: avoid_print
      print('  close ${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)} '
          '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)}');
      expect(r.width, greaterThanOrEqualTo(44.0),
          reason: 'the close button is ${r.width} wide, under the 44 floor');
      expect(r.height, greaterThanOrEqualTo(44.0),
          reason: 'the close button is ${r.height} tall, under the 44 floor');
      expect(r.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the close button is ${r.bottom - top} px behind the keyboard');

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing,
          reason: 'tapping close did not close the picker');
      expect(find.byKey(const ValueKey('np-add-to-playlist')), findsOneWidget,
          reason: 'closing the picker closed the page under it as well');
    });

    testWidgets('a drag down leaves the picker with the keyboard up at the '
        'floor in $name', (tester) async {
      await openPicker(tester, const Size(360, 480), 2.0, lang, keyboard: 200);
      final sheet = find.byType(BottomSheet);
      await tester.drag(sheet, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing,
          reason: 'dragging the sheet down did not close it, and with the panel '
              'filling the window a drag is one of the two ways out');
      expect(find.byKey(const ValueKey('np-add-to-playlist')), findsOneWidget,
          reason: 'the drag closed the page under the sheet as well');
    });

    testWidgets('back leaves the picker, not the page, with the keyboard up at '
        'the floor in $name', (tester) async {
      await openPicker(tester, const Size(360, 480), 2.0, lang, keyboard: 200);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing,
          reason: 'back did not close the picker');
      expect(find.byKey(const ValueKey('np-add-to-playlist')), findsOneWidget,
          reason: 'back closed the page instead of the sheet, which on a phone '
              'is a lost screen rather than a dismissed one');
    });
  }

  // The dialog the picker opens for a new name, with the keyboard up, at the
  // floor. It is the second half of the keyboard thread: the field is
  // autofocused, so the keyboard is up the moment the dialog appears, and the
  // sheet that asked for it is still underneath.
  //
  // Measured, at 360x480 at 2x with a 200 tall keyboard: the dialog's surface
  // 22..258, the name field 111..175, Cancel and Save 200..248, the keyboard from
  // 280 - so the whole dialog is above it, in both languages. Nothing found: the
  // frame already tightens its inset padding when the keyboard is up, and these
  // cases are here to keep it that way rather than because they caught something.
  //
  // Plant, and a correction worth keeping: taking the frame's tight padding away
  // moves nothing at the floor, because Dialog applies the keyboard inset itself
  // and the dialog is short enough to fit either way - the plant did not fire and
  // the case is a statement of the good state rather than a trap. What does fire
  // is the autofocus: `autofocus: false` on the name field fails these cases with
  // "the name field did not take focus, so the keyboard this case puts on screen
  // is not the one the dialog asked for".
  for (final c in [
    (const Size(360, 480), 2.0, GxLang.en, 200.0),
    (const Size(360, 480), 2.0, GxLang.ar, 200.0),
    (const Size(420, 820), 2.0, GxLang.en, 280.0),
    (const Size(360, 480), 1.0, GxLang.en, 200.0),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the new-playlist dialog stays above the keyboard at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text in $lang '
        'with a ${c.$4.toInt()} tall keyboard', (tester) async {
      await openPicker(tester, c.$1, c.$2, c.$3, keyboard: c.$4);
      final before = tester.takeException();
      expect(before, isNull,
          reason: 'the picker overflowed before the dialog was even opened');

      await tester.tap(find.byKey(const ValueKey('pick-new')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull,
          reason: 'the new-playlist dialog overflowed with the keyboard up at '
              '${c.$2}x');

      final top = c.$1.height - c.$4;
      final surface = tester.getRect(find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first);
      final field = find.byKey(const ValueKey('new-playlist-name'));
      final save = find.widgetWithText(FilledButton, tr('Save'));
      final cancel = find.widgetWithText(TextButton, tr('Cancel'));
      expect(field, findsOneWidget, reason: 'the dialog drew no name field');
      expect(save, findsOneWidget, reason: 'the dialog drew no Save button');
      expect(cancel, findsOneWidget, reason: 'the dialog drew no Cancel button');
      final fieldRect = tester.getRect(field);
      final saveRect = tester.getRect(save);
      final cancelRect = tester.getRect(cancel);
      // ignore: avoid_print
      print('new playlist with a keyboard ${c.$1.width.toInt()}x'
          '${c.$1.height.toInt()} at ${c.$2}x $lang: keyboard from '
          '${top.toStringAsFixed(0)}, dialog ${surface.top.toStringAsFixed(0)}..'
          '${surface.bottom.toStringAsFixed(0)}, field '
          '${fieldRect.top.toStringAsFixed(0)}..${fieldRect.bottom.toStringAsFixed(0)}, '
          'cancel ${cancelRect.top.toStringAsFixed(0)}..'
          '${cancelRect.bottom.toStringAsFixed(0)}, save '
          '${saveRect.top.toStringAsFixed(0)}..${saveRect.bottom.toStringAsFixed(0)}');

      // The sheet that opened this dialog is still behind it: a case that
      // measured a dialog floating over nothing would not be this one.
      expect(find.byType(BottomSheet), findsOneWidget,
          reason: 'the picker is gone, so this case is not measuring the stack '
              'a person sees');

      expect(surface.top, greaterThanOrEqualTo(0.0),
          reason: 'the dialog starts ${surface.top} px above the window');
      expect(surface.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the dialog ends ${surface.bottom - top} px behind the '
              'keyboard');
      for (final (name, r) in [
        ('the name field', fieldRect),
        ('Cancel', cancelRect),
        ('Save', saveRect),
      ]) {
        expect(r.bottom, lessThanOrEqualTo(top + 0.5),
            reason: '$name is ${r.bottom - top} px behind the keyboard at '
                '${c.$2}x $lang');
        expect(r.top, greaterThanOrEqualTo(surface.top - 0.5),
            reason: '$name starts above the dialog');
        expect(r.left, greaterThanOrEqualTo(surface.left - 0.5),
            reason: '$name starts off the left of the dialog');
        expect(r.right, lessThanOrEqualTo(surface.right + 0.5),
            reason: '$name runs ${r.right - surface.right} px off the right of '
                'the dialog');
      }

      // Autofocus: the keyboard this case simulates is the one the field asked
      // for, so the field has to be the thing that holds focus.
      final editable = tester.state<EditableTextState>(
          find.descendant(of: field, matching: find.byType(EditableText)));
      expect(editable.widget.focusNode.hasFocus, isTrue,
          reason: 'the name field did not take focus, so the keyboard this case '
              'puts on screen is not the one the dialog asked for');
    });
  }

  // A keyboard that is not the polite 200. At the floor at 2x a 280 tall
  // keyboard leaves 200 above it, and the sheet's own fixed parts come to 191 -
  // handle 24, header 55, filter field 50, gaps 7, the pinned row 55 - so a
  // pinned row overflowed the sheet by 15 px and was drawn past the keyboard.
  // Below 240 of room the row now scrolls with the list instead of being pinned,
  // which keeps it reachable and keeps the header and the close button.
  for (final lang in [GxLang.en, GxLang.ar]) {
    final name = lang == GxLang.ar ? 'ar' : 'en';
    testWidgets('the picker keeps the new-playlist row reachable under a 280 '
        'tall keyboard at the floor in $name', (tester) async {
      await openPicker(tester, const Size(360, 480), 2.0, lang, keyboard: 280);
      const top = 480.0 - 280.0;
      final sheetList = find.descendant(
          of: find.byType(BottomSheet), matching: find.byType(ListView));
      final list = tester.getRect(sheetList);
      // ignore: avoid_print
      print('280 keyboard $name: keyboard from $top, list '
          '${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)}');
      expect(tester.takeException(), isNull,
          reason: 'the picker overflowed with a 280 tall keyboard at the floor, '
              'where its own fixed parts are more than the room left');

      final newRow = find.byKey(const ValueKey('pick-new'));
      // A fixed run of drags, not a drag-until-found: the row is built as soon
      // as part of it is visible, and at 41 of list a 55 tall row is built while
      // it is still clipped. The list is short enough that this lands at its end.
      for (var i = 0; i < 8; i++) {
        await tester.drag(sheetList, const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      expect(newRow, findsOneWidget,
          reason: 'the new-playlist row never came into the list under a 280 '
              'tall keyboard, so there is no way to make a playlist at all');
      final r = tester.getRect(newRow);
      final mid = (r.top + r.bottom) / 2;
      // ignore: avoid_print
      print('  new row ${r.top.toStringAsFixed(0)}..'
          '${r.bottom.toStringAsFixed(0)}, list ${list.top.toStringAsFixed(0)}..'
          '${list.bottom.toStringAsFixed(0)}');
      expect(mid, inInclusiveRange(list.top - 0.5, list.bottom + 0.5),
          reason: 'the new-playlist row\'s middle is at $mid, outside the list '
              '${list.top}..${list.bottom}, so it cannot be tapped');
      // The middle, not the box: the row is taller than the list under a 280
      // tall keyboard, so it is clipped at an edge and its middle is the thing
      // that decides whether a thumb can land on it.
      expect(mid, lessThanOrEqualTo(top + 0.5),
          reason: 'the new-playlist row\'s middle is ${mid - top} px behind the '
              'keyboard');
    });
  }
}
