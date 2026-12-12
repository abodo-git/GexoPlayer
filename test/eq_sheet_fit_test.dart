import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The equalizer sheet at a large text setting and at the medium floor.
///
/// The sheet is a scroll view over a 190 tall band row: a preamp and ten bands,
/// each a slider with its frequency under it. At 2x the labels are twice as
/// tall and the sliders are the same width, which is the arrangement that goes
/// wrong first on a narrow window.
///
/// The smallest case is 520 wide, not the medium layout's 420 floor: the top bar
/// hides the equalizer button below 520 (compact is width < 520), so there is no
/// way to open this sheet in a narrower window and nothing to measure there.
///
/// The reach step is a guard at these sizes, not a live constraint: at 520x600
/// with 2x text the content ends at 590 in a 600 tall sheet, so nothing has to
/// scroll. What makes it live is a sheet that is not scroll-controlled - capped
/// at 337 instead of 600 - and then the drag is what brings the reset row back
/// to 536..576. Capping the sheet and disabling its scroll in the same edit
/// leaves the reset row 252.5px below the sheet and the test fails, so the step
/// measures the scroll rather than passing on a layout that never needed it.
///
/// Threshold, named first: at each case the sheet's frame is inside the window,
/// its scroll view's viewport is inside the sheet, every slider and every
/// frequency label is horizontally inside the sheet, a drag to the end brings
/// the last control inside the sheet, nothing overflows, and the ten band labels
/// are all there.
Future<void> openEq(WidgetTester tester, Size size, double scale) async {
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
  await tester.tap(find.byIcon(Icons.tune));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  const bands = ['60', '170', '310', '600', '1K', '3K', '6K', '12K', '14K', '16K'];

  for (final c in [
    (const Size(540, 860), 1.0),
    (const Size(540, 860), 2.0),
    (const Size(520, 600), 2.0),
  ]) {
    testWidgets('the equalizer fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openEq(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the equalizer sheet: '
              '$arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      final sheet = tester.getRect(find.byType(BottomSheet));
      final view = tester.getRect(find.byType(SingleChildScrollView).first);
      final sliders = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Slider),
      );
      final labels = [
        for (final b in bands)
          find.descendant(of: find.byType(BottomSheet), matching: find.text(b)),
      ];
      // ignore: avoid_print
      print('eq ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          'view ${view.top.toStringAsFixed(0)}..${view.bottom.toStringAsFixed(0)}, '
          '${sliders.evaluate().length} sliders, '
          '${labels.where((f) => f.evaluate().isNotEmpty).length} of 10 labels');

      expect(labels.where((f) => f.evaluate().isNotEmpty).length, 10,
          reason: 'the equalizer drew fewer than ten band labels at ${c.$2}x');
      expect(sliders.evaluate(), isNotEmpty,
          reason: 'the equalizer drew no slider to measure');
      expect(sheet.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the sheet starts above the top of the window');
      expect(sheet.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the sheet ends ${sheet.bottom - window.bottom} px below the '
              'window');
      expect(view.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the scroll view starts above the sheet');
      expect(view.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the scroll view ends ${view.bottom - sheet.bottom} px below '
              'the sheet');

      for (final e in sliders.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a slider starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a slider runs ${r.right - sheet.right} px off the right of '
                'the sheet at ${c.$2}x');
      }
      for (final f in labels) {
        final r = tester.getRect(f.first);
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a band label starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a band label runs ${r.right - sheet.right} px off the '
                'right of the sheet at ${c.$2}x');
      }

      // The reset row is the last thing in this sheet: drag the scroll to its
      // end and it has to be inside.
      final reset = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(tr('Reset')),
      );
      expect(reset, findsWidgets, reason: 'the sheet has no reset row');
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(SingleChildScrollView).first,
            const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      final end = tester.getRect(reset.first);
      // ignore: avoid_print
      print('after the drag: reset ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the reset row is ${sheet.top - end.top} px above the sheet');
      expect(end.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the reset row is still ${end.bottom - sheet.bottom} px below '
              'the sheet after dragging it to the end');
      expect(tester.takeException(), isNull,
          reason: 'the equalizer overflowed at ${c.$2}x text');
    });
  }
}
