import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The medium layout at its own floor, at 1x and at 2x.
///
/// The medium layout declares 420x600 as its minimum and the window enforces it,
/// so that is a window a user can be sitting in. It is the narrow column with the
/// card over the list - the shape most affected by a large text setting, because
/// every row in it grows while the window does not.
///
/// Threshold, named first: at each case every control the page draws is fully
/// inside the window, nothing overflows, and the count of controls is above zero.
///
/// Three plants moved nothing, and they are recorded rather than dressed up: a
/// header that never drops its wordmark, a header with its give-things-up ladder
/// removed entirely, and a header with an extra button nobody budgeted for. At
/// 420 wide the header gives up the wordmark and keeps its controls, so every one
/// of them stayed inside. The value of this file is therefore a guard: a control
/// added later that lands outside the window fails it, and a regression that
/// makes the bar wider fails it, but at 420 today nothing does.
///
/// The first version of this file reported a 127px overflow and a Menu button
/// outside the window, and that was the instrument: it built a MediaQuery with
/// fixed 760x600 data and then resized the view, so the page laid itself out for
/// 760 inside a 420 window. The scale now comes from the platform dispatcher, so
/// the MediaQuery follows the view.
Future<void> openMedium(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  // Open roomy, step the mode control to medium (full -> mini -> medium), then
  // resize: the page picks its layout from its saved mode, not from the window.
  tester.view.physicalSize = const Size(760, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  // The scale comes from the platform, not from a MediaQuery widget with fixed
  // data: a fixed one keeps reporting the size it was built with after the view
  // is resized, and the page then lays itself out for 760 inside a 420 window.
  // That is what made the first version of this file report a 127px overflow
  // that a real window does not have.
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
  for (var i = 0; i < 2; i++) {
    await tester.tap(find.byKey(const ValueKey('mini-toggle')));
    await tester.pumpAndSettle();
  }
  tester.view.physicalSize = size;
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 600), 1.0),
    (const Size(420, 600), 2.0),
  ]) {
    testWidgets('the medium layout fits at its floor at ${c.$2}x text',
        (tester) async {
      await openMedium(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final window = Offset.zero & c.$1;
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
      // ignore: avoid_print
      print('medium ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          '$measured controls, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the medium layout drew no control to measure');
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the medium layout overflowed at its own floor with ${c.$2}x '
              'text');
    });
  }
}
