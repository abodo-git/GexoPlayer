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
Future<void> openSettings(WidgetTester tester, Size size, double scale) async {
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
    (const Size(420, 820), 1.0),
    (const Size(420, 820), 2.0),
    (const Size(360, 480), 2.0),
  ]) {
    testWidgets('the settings sheet fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openSettings(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the settings sheet: '
              '$arrived for a 10px unit');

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
    });
  }
}
