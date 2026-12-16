import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The playlists sheet's smart chips at a large text setting and at the floor.
///
/// The chips are a horizontal row inside a sheet: each one is a name and a count,
/// and at 2x each is wider. A horizontal row that does not scroll strands its
/// last chip past the edge where nothing can reach it, and a chip taller than the
/// row it sits in is clipped instead of read.
///
/// Threshold, named first: at each case every chip is vertically inside the
/// sheet, a horizontal drag brings the last chip fully inside the sheet's width,
/// nothing overflows, and the row drew every chip it declares.
///
/// Added with the Arabic and floor cases: measured at 2x, 4 chips at 420x820 in
/// Arabic with the last at 12..214 in a 0..420 sheet, 3 chips at 360x480 with the
/// last at 12..214 in 0..360 in Arabic and 102..348 in English. Nothing clipped,
/// nothing overflowing, every chip reachable.
///
/// Two traps this file laid, both in the test rather than the app. The drag has to
/// point the way the row scrolls: leftwards in English, rightwards in Arabic -
/// dragging the English way in Arabic never moved the row, and the case reported a
/// last chip that could not be reached. And tapping a chip is not "selecting" it:
/// pressing one plays that smart list and closes the sheet, so an assertion that
/// the row still holds its chips afterwards was measuring the wrong thing and was
/// removed rather than tuned.
Future<void> openSheet(WidgetTester tester, Size size, double scale,
    [GxLang lang = GxLang.en]) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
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
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    // Arabic at 2x: every chip's label is a different word, and at the floor the
    // row has the least width to scroll in.
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the smart chips fit at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      await openSheet(tester, c.$1, c.$2, c.$3);

      final sheet = tester.getRect(find.byType(BottomSheet));
      final chips = find.byWidgetPredicate(
          (w) => w.key.toString().contains('smart-'));
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');
      // ignore: avoid_print
      print('chips ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'sheet ${sheet.left.toStringAsFixed(0)}..'
          '${sheet.right.toStringAsFixed(0)}, ${chips.evaluate().length} chips');

      expect(chips, findsWidgets, reason: 'the row drew no chip to measure');
      for (final e in chips.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.top, greaterThanOrEqualTo(sheet.top - 0.5),
            reason: 'a chip starts above the sheet');
        expect(r.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
            reason: 'a chip ends ${r.bottom - sheet.bottom} px below the sheet '
                'at ${c.$2}x, so it is clipped instead of read');
      }

      // The row is horizontal and lazy: it builds a chip only when the row is
      // scrolled to it, so the reach is on the last chip the app declares, not
      // on the last one that happens to be built.
      final last = find.byKey(ValueKey('smart-${GxSmart.values.last.name}'));
      for (var i = 0; i < 6; i++) {
        if (last.evaluate().isNotEmpty) {
          final r = tester.getRect(last);
          if (r.left >= sheet.left - 0.5 && r.right <= sheet.right + 0.5) break;
        }
        // The row scrolls toward its end in the reading direction: leftwards in
        // English, rightwards in Arabic. Dragging the English way in Arabic never
        // moved the row, which is how the first Arabic case failed - the app was
        // fine, the gesture was pointing the wrong way.
        await tester.drag(find.byKey(const ValueKey('smart-chips')),
            Offset(c.$3 == GxLang.ar ? 200 : -200, 0));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last smart chip never came into the row at ${c.$2}x: the '
              'row cannot be scrolled to it');
      final r = tester.getRect(last);
      // ignore: avoid_print
      print('last chip ${r.left.toStringAsFixed(0)}..'
          '${r.right.toStringAsFixed(0)} in a sheet '
          '${sheet.left.toStringAsFixed(0)}..${sheet.right.toStringAsFixed(0)}');
      expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
          reason: 'the last chip runs ${r.right - sheet.right} px past the sheet '
              'after dragging the row to its end');
      expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
          reason: 'the last chip starts ${sheet.left - r.left} px before the '
              'sheet after dragging the row to its end');
      expect(tester.takeException(), isNull,
          reason: 'the chips row overflowed at ${c.$2}x text');
    });
  }
}
