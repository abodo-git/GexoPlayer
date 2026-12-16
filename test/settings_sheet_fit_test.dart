import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The settings sheet at a large text setting and at the window's floor.
///
/// test/text_scale_test.dart measures this sheet's rows left and right at 2x on
/// a roomy window. What it does not measure is whether the sheet is inside the
/// window, whether its scroll view has a viewport at all, and whether the
/// controls under the fold can be reached - which is where a sheet that hugs its
/// content goes wrong on a short window. At 360x480 the sheet is capped at 270
/// tall while its content at 2x is several times that, so everything here is
/// about the scroll, not the fit.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// its scroll view's viewport is inside the sheet, every control is horizontally
/// inside the sheet, a drag to the end brings the last control inside the sheet,
/// nothing overflows, and the number of controls measured is above zero.
///
/// Added with the Arabic cases: every line inside a row needs no more height than
/// the box it has, and stays inside the row it belongs to. The two-line tiles are
/// the tight ones - their subtitle is set at 11px and the tile's own minimum
/// height is written for one line - and Arabic makes both lines longer.
///
/// Measured on the three keyed rows at 2x: 64 to 65 tall at 420x820 with lines
/// 48-49 and 62-64, 112-113 at 360x480 where "Show remaining time" wraps to two
/// lines, and 97 at 900x620 where the subtitle fits on one line. Nothing clipped,
/// nothing outside its row.
///
/// Two plants, and each one fired. The system-title-bar subtitle in a 20-tall box:
/// the 1x case still passes, because 16 fits in 20, and all five 2x cases fail with
/// "needs 62.0, has 20.0" (93 at the narrow window, 64 and 32 in Arabic). The tray
/// row wrapped in a 40-tall box: all six fail, the 1x case on a line outside the
/// row and the 2x ones on "needs 49.0, has 40.0". So a row that grows to fit its
/// content keeps its lines inside, and a row that cannot grow squeezes them.
///
/// One instrument error, kept because it is the trap this sheet lays: the Arabic
/// guard first read the direction off the BottomSheet widget's own element, which
/// sits above the builder that supplies the direction, so it reported the page's
/// default and called a correct RTL sheet LTR on all three cases. The direction has
/// to be read on an element inside the sheet's content.
Future<void> openSettings(WidgetTester tester, Size size, double scale,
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
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        frame: FakeFramePort(),
      ),
    ),
  ));
  await tester.pump();
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Settings')));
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
    testWidgets('the settings sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openSettings(tester, c.$1, c.$2, c.$3);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the settings sheet: '
              '$arrived for a 10px unit');

      if (c.$3 == GxLang.ar) {
        // Two guards on the Arabic cases: a sheet that quietly stayed LTR, or a
        // row that quietly stayed English, would measure the wrong thing and
        // still pass everything below.
        // The direction has to be read inside the sheet's own content: the
        // BottomSheet widget itself sits above the builder that supplies the
        // direction, so reading it there reports the page's default and calls a
        // correct sheet LTR. That is how this check first failed.
        expect(
            Directionality.of(
                tester.element(find.byKey(const ValueKey('show-remaining')))),
            TextDirection.rtl,
            reason: 'the settings sheet is LTR in Arabic, so this case measures '
                'the English one');
        final arabic = find
            .descendant(of: find.byType(BottomSheet), matching: find.byType(Text))
            .evaluate()
            .where((e) =>
                RegExp(r'[\u0600-\u06FF]').hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'no row came out in Arabic');
      }

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final view = tester.getRect(find.byType(SingleChildScrollView).first);
      final controls = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate((w) =>
            w is SwitchListTile ||
            w is ListTile ||
            w is ChoiceChip ||
            w is TextButton ||
            w is FilledButton),
      );
      final count = controls.evaluate().length;
      final last = find.byKey(const ValueKey('start-hidden-flag'));
      // ignore: avoid_print
      print('settings ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'view ${view.top.toStringAsFixed(0)}..${view.bottom.toStringAsFixed(0)}, '
          '$count controls');

      expect(count, greaterThan(0),
          reason: 'the settings sheet drew no control to measure');
      expect(sheet.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the sheet starts above the top of the window');
      expect(sheet.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the sheet ends ${sheet.bottom - window.bottom} px below the '
              'window');
      expect(view.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the scroll view starts above the sheet');
      expect(view.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the scroll view ends ${view.bottom - sheet.bottom} px below '
              'the sheet, so the controls under it cannot be scrolled to');

      for (final e in controls.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a control starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a control runs ${r.right - sheet.right} px off the right '
                'of the sheet at ${c.$2}x');
      }

      // The tray row is the last thing in this sheet, so it is the control that
      // a window too short strands. Drag the scroll to its end and it has to be
      // inside the sheet.
      expect(last, findsOneWidget,
          reason: 'the sheet has no tray row, so there is nothing at the end of '
              'it to reach');
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(SingleChildScrollView).first,
            const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: tray row ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the last control is ${sheet.top - end.top} px above the sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the last control is still ${end.bottom - sheet.bottom} px '
              'below the sheet after dragging it to the end');
      expect(tester.takeException(), isNull,
          reason: 'the settings sheet overflowed at ${c.$2}x text');

      // Every line inside a row: no more height than it has, and inside the row
      // it belongs to. The rows are the three keyed tiles; the loose headings
      // and the chips are measured by the horizontal pass above.
      final rowsSeen = <String>[];
      final squeezed = <String>[];
      final escaped = <String>[];
      final rowHeights = <String>[];
      for (final k in const [
        'show-remaining',
        'native-title-bar',
        'start-hidden-flag',
      ]) {
        final row = find.byKey(ValueKey(k));
        if (row.evaluate().isEmpty) continue;
        rowsSeen.add(k);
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
          '$lang: ${rowHeights.join(", ")}');
      expect(rowsSeen, hasLength(3),
          reason: 'only ${rowsSeen.length} of the three keyed rows were drawn: '
              '${rowsSeen.join(", ")}');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
      expect(escaped, isEmpty,
          reason: 'these lines sit outside their row: ${escaped.join("; ")}');
    });
  }
}
