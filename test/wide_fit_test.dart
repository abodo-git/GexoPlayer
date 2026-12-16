import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The wide, two-column layout at 1200x800, at 1x and at 2x.
///
/// Above 1000 wide the page splits: a fixed 380-wide pane on the left (cover,
/// title, favourite) and the playlist on the right. The floor tests below it
/// only ever measure one column, and a plant that pushed the two-column
/// threshold down to 800 moved nothing at 900 - so this is the first place the
/// two-column arrangement is actually drawn and measured.
///
/// Thresholds, named first:
///   - the scale arrived on the page itself, not on a wrapper;
///   - the split is real: exactly one 380-wide SizedBox spans the body, starting
///     at the left edge and taller than half the window, and controls are drawn
///     to the right of it;
///   - every control the page draws is inside the window, and nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data: the page lays itself out from the window it is actually in,
/// and a fixed MediaQuery keeps reporting the size it was built with.
///
/// Three plants, and what each one proved:
///   - pane width 380 -> 900: both cases fail, on the pane count, because there
///     is no longer a 380-wide SizedBox to find.
///   - two-column threshold 1000 -> 1250, so 1200 draws one column: both cases
///     fail, on the pane count, "expected exactly one 380-wide pane, found 0".
///     This is the plant that matters for the first threshold: without it the
///     file could pass while measuring a single column and calling it wide.
///   - the right column given a fixed 1000 width instead of Expanded: both
///     cases fail on the fit checks - 4 controls outside the window (Track
///     actions at x 1299..1343 in a 1200-wide window) and "A RenderFlex
///     overflowed by 180 pixels on the right". That is the plant that proves
///     the fit assertions are live rather than decorative.
/// The first two fire on the same assertion, so they say nothing about the fit
/// checks; the third is the one that does.
Future<void> openWide(WidgetTester tester, Size size, double scale,
    {GxLang lang = GxLang.en}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: demoTracks(),
      frame: FakeFramePort(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(1200, 800), 1.0),
    (const Size(1200, 800), 2.0),
  ]) {
    testWidgets('the wide layout holds at 1200x800 at ${c.$2}x text',
        (tester) async {
      await openWide(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      // The split itself. Without this the case could pass while drawing one
      // column and claiming to have measured two.
      final panes = find
          .byWidgetPredicate((w) => w is SizedBox && w.width == 380)
          .evaluate()
          .toList();
      expect(panes.length, 1,
          reason: 'expected exactly one 380-wide pane, found ${panes.length}');
      final pane = tester.getRect(find.byWidget(panes.single.widget));
      expect(pane.left, closeTo(0, 0.5),
          reason: 'the pane does not start at the left edge: $pane');
      expect(pane.width, closeTo(380, 0.5),
          reason: 'the pane is not 380 wide: $pane');
      expect(pane.height, greaterThan(c.$1.height / 2),
          reason: 'the pane does not span the body: $pane');

      final window = Offset.zero & c.$1;
      var measured = 0;
      var rightOfPane = 0;
      final outside = <String>[];
      for (final e in find
          .byWidgetPredicate(
              (w) => w is GxIconButton || w is IconButton || w is Slider)
          .evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.isEmpty) continue;
        measured++;
        if (r.left >= pane.right) rightOfPane++;
        final w = e.widget;
        final name =
            w is GxIconButton ? 'icon:${w.tooltip}' : w.runtimeType.toString();
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('$name ${r.left.toStringAsFixed(0)},'
              '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
              '${r.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('wide ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          '$measured controls, $rightOfPane right of the pane, '
          '${outside.length} outside, overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the wide layout drew no control to measure');
      expect(rightOfPane, greaterThan(2),
          reason: 'the right column drew nothing: $rightOfPane controls right '
              'of the pane');
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the wide layout overflowed at 1200x800 with ${c.$2}x text');
    });
  }

  // Wide and short, which the cases above never were: 1200x800 is a tall window
  // and the pane's cover is width-capped there, so the height never entered the
  // sum. At 1200x480 with 2x text the pane is 456 tall, the rows under the cover
  // come to about 200, and the cover's 340 width budget pushed the favourite
  // button to 564..608 - 84 px below a 480-tall window. The pane scrolls, so it
  // was reachable, but a control that needs a scroll on the main surface is a
  // control that is not there, and nothing reported it: no overflow, no clipped
  // line, just a button outside the window.
  //
  // The order, named first: on this pane the cover gives way and the title, the
  // subtitle and the favourite button do not. It now takes at most 55% of the
  // pane's height, so a tall window still gets its full width budget and a short
  // one takes the space from the cover.
  //
  // Measured after the change at 1200x480: 17 controls at 2x, 18 at 1x, none
  // outside the window in either language, and the favourite button at 400..444
  // of 480 at 2x.
  //
  // Plant: the height budget removed again - `byHeight` set to a large constant -
  // and every case fails with "these controls are outside the window:
  // icon:Add favorite 172,564..216,608".
  for (final c in <(Size, double, GxLang)>[
    (const Size(1200, 480), 2.0, GxLang.en),
    (const Size(1200, 480), 2.0, GxLang.ar),
    (const Size(1200, 480), 1.0, GxLang.en),
    (const Size(1200, 600), 2.0, GxLang.en),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the wide layout holds on a short window at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x in $lang',
        (tester) async {
      await openWide(tester, c.$1, c.$2, lang: c.$3);
      final window = Offset.zero & c.$1;
      final panes = find
          .byWidgetPredicate((w) => w is SizedBox && w.width == 380)
          .evaluate()
          .toList();
      expect(panes.length, 1,
          reason: 'expected exactly one 380-wide pane, found ${panes.length}');
      final pane = tester.getRect(find.byWidget(panes.single.widget));

      var measured = 0;
      final outside = <String>[];
      for (final e in find
          .byWidgetPredicate(
              (w) => w is GxIconButton || w is IconButton || w is Slider)
          .evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.isEmpty) continue;
        measured++;
        final w = e.widget;
        final name =
            w is GxIconButton ? 'icon:${w.tooltip}' : w.runtimeType.toString();
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('$name ${r.left.toStringAsFixed(0)},'
              '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
              '${r.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // The pane's own rows, named: the favourite button is the one that fell
      // below the fold, and it is the one this case is about.
      final fav = find.byTooltip(tr('Add favorite'));
      final favRect = fav.evaluate().isEmpty ? null : tester.getRect(fav.first);
      // ignore: avoid_print
      print('wide short ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: pane ${pane.top.toStringAsFixed(0)}..'
          '${pane.bottom.toStringAsFixed(0)}, $measured controls, '
          '${outside.length} outside, favourite '
          '${favRect == null ? "none" : "${favRect.top.toStringAsFixed(0)}.."
              "${favRect.bottom.toStringAsFixed(0)}"}, '
          'overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the wide layout drew no control to measure');
      expect(favRect, isNotNull,
          reason: 'the pane drew no favourite button, so this case cannot say '
              'whether it is above the fold');
      expect(favRect!.bottom, lessThanOrEqualTo(pane.bottom + 0.5),
          reason: 'the favourite button ends ${favRect.bottom - pane.bottom} '
              'px below the pane at ${c.$2}x $lang - inside the window and '
              'outside the pane is a button clipped by the scroll viewport, not '
              'one on screen');
      // And the cover it gave that room up for: present at a real size, or not
      // there at all. A 3 px cover is a speck, not a smaller cover - measured at
      // 1200x480 with 2x text, where the rows take 183 of the 194 the pane has.
      final cover = find.descendant(
          of: find.byWidget(panes.single.widget), matching: find.byType(Image));
      final coverRect =
          cover.evaluate().isEmpty ? null : tester.getRect(cover.first);
      if (coverRect != null) {
        expect(coverRect.width, greaterThanOrEqualTo(40.0),
            reason: 'the cover is ${coverRect.width} wide, between nothing and '
                'the 40 this case keeps');
      }
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the wide layout overflowed on a short window at ${c.$2}x');
    });
  }
}
