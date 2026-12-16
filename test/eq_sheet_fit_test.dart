import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The equalizer sheet at a large text setting and at the medium floor.
///
/// The sheet is a scroll view over a 190 tall band row: a preamp and ten bands,
/// each a slider with its frequency under it. At 2x the labels are twice as
/// tall and the sliders are the same width, which is the arrangement that goes
/// wrong first on a narrow window.
///
/// The smallest case was 520 wide for a while, on the reasoning that the top bar
/// hides the equalizer button below 520 so there was nothing to open and nothing
/// to measure. That reasoning was wrong twice over: a control that disappears
/// below a width is unreachable functionality unless another route exists, and one
/// does - the overflow menu. Measured at 360 wide: the top bar's button is not
/// drawn (0 found), the menu offers "Equalizer", and tapping it opens the same
/// sheet, in both languages. So the floor is a case like any other, reached
/// through the menu.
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
/// Added with the Arabic cases: every line in the sheet needs no more height than
/// the box it has. The band row is a fixed 190 tall and holds ten columns of a
/// value, a slider and a frequency; at 2x those two lines are twice as tall in a
/// box that did not grow, so they are the part that has to be checked.
///
/// Measured: 44 lines in the sheet at every case, nothing squeezed, in both
/// languages at 540x860 1x and 2x and at 520x600 2x.
///
/// One instrument error: the Arabic guard first read the direction off a slider,
/// which reports LTR by design - the band row is deliberately LTR in every
/// language, bass at the left - so it called a correct Arabic sheet English. The
/// direction is read on the title now.
///
/// Plant: the band value in a 14-tall box fires both 2x cases - "needs 26.0, has
/// 14.0" - and leaves the 1x case green, because 13 fits in 14.
Future<void> openEq(WidgetTester tester, Size size, double scale,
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
      ),
    ),
  ));
  await tester.pumpAndSettle();
  // Below 520 wide the top bar hides its equalizer button, so the sheet's route
  // there is the overflow menu. Both are tried, so a case at the floor measures
  // the same sheet the wide cases do instead of skipping.
  final direct = find.byIcon(Icons.tune);
  if (direct.evaluate().isNotEmpty) {
    await tester.tap(direct.first);
  } else {
    await tester.tap(find.byKey(const ValueKey('more-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Equalizer')).last);
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  const bands = ['60', '170', '310', '600', '1K', '3K', '6K', '12K', '14K', '16K'];

  for (final c in [
    (const Size(540, 860), 1.0, GxLang.en),
    (const Size(540, 860), 2.0, GxLang.en),
    (const Size(520, 600), 2.0, GxLang.en),
    (const Size(540, 860), 2.0, GxLang.ar),
    (const Size(520, 600), 2.0, GxLang.ar),
    // The floor, reached through the overflow menu because the top bar has no
    // room for the button there. The sheet is the same sheet; this is the box it
    // gets at the smallest window the app allows.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the equalizer fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openEq(tester, c.$1, c.$2, c.$3);

      if (c.$3 == GxLang.ar) {
        // Read the direction inside the sheet, and not on a slider: the band row
        // is deliberately LTR in every language - a frequency axis is physical,
        // bass at the left - so a slider reports LTR in Arabic by design and
        // would call a correct sheet English. The title sits in the sheet's own
        // direction.
        expect(Directionality.of(tester.element(find.text(tr('Equalizer')))),
            TextDirection.rtl,
            reason: 'the sheet is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(
                of: find.byType(BottomSheet), matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'no label came out in Arabic');
      }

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

      // Every line in the sheet: no more height than it has.
      final squeezed = <String>[];
      final heights = <String>[];
      for (final t in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(Text))
          .evaluate()) {
        final w = t.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        if (r.isEmpty) continue;
        heights.add(r.height.toStringAsFixed(0));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      // ignore: avoid_print
      print('eq lines ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: ${heights.length} lines, '
          '${squeezed.length} squeezed');
      expect(heights.length, greaterThanOrEqualTo(10),
          reason: 'only ${heights.length} lines were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
    });
  }

  // Reach, not fit: below 520 wide the top bar hides the equalizer button, so the
  // sheet's only route is the overflow menu. If that route is gone too, a person
  // with a narrow window cannot reach the equalizer at all and nothing on screen
  // says it exists. This case opens it the way a thumb would and requires the
  // sheet itself.
  for (final lang in <GxLang>[GxLang.en, GxLang.ar]) {
    testWidgets('the equalizer is reachable at the floor through the menu, '
        '${lang.name}', (tester) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(360, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ));
      await tester.pumpAndSettle();

      // The top bar's own equalizer button is not drawn at this width, and that
      // is the reason this case exists.
      final direct = find.byTooltip(tr('Equalizer'));
      // ignore: avoid_print
      print('eq reach ${lang.name}: direct button '
          '${direct.evaluate().length} at 360 wide');

      final menu = find.byKey(const ValueKey('more-menu-button'));
      expect(menu, findsOneWidget,
          reason: 'the overflow menu is not drawn at 360 wide, so there is no '
              'route to the equalizer at all');
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final item = find.text(tr('Equalizer')).last;
      expect(item, findsOneWidget,
          reason: 'the overflow menu does not offer the equalizer at 360 wide');
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.byType(GxEqSheet), findsOneWidget,
          reason: 'tapping the menu item did not open the equalizer sheet');
      // ignore: avoid_print
      print('eq reach ${lang.name}: opened through the menu');
    });
  }

  testWidgets('a band value is printed once, not twice at two precisions', (
    tester,
  ) async {
    // The sheet used to print every band twice: once above its slider with no
    // decimals, and again along the bottom as "0.0  0.0  ... dB". One number,
    // one place, and the one that stays is the one that moves with the band.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => GxEqSheet.show(
                c,
                engine: engine,
                palette: modernPalette,
                onChanged: () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0.0  0.0'), findsNothing);
    // The unit is not dropped along with the duplicate line: it is written
    // once, on the axis, not once per slider.
    expect(find.textContaining('dB'), findsOneWidget);
  });
}
