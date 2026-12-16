import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The transport's buttons at 2x: do they still measure 44?
///
/// The row of buttons is wrapped in a FittedBox with BoxFit.scaleDown, so when
/// the row is wider than the window it shrinks instead of overflowing. That is
/// the right trade for a layout - the transport must never leave the window -
/// but it is silent: a button can be scaled to 30 pixels wide and still be
/// inside the window, still pass a "no overflow" check, and still be the thing a
/// thumb has to hit.
///
/// The app declares 44 as the floor itself, in gxCompact: "This one subtracts 4,
/// so the target is 44 and the glyph is the same size it was." So this measures
/// the rendered size of every transport button at 2x, at the sizes the app
/// allows, and fails under 44 in either direction.
///
/// Thresholds, named first, in every case:
///   - every transport button is drawn and is fully inside the window;
///   - every one measures at least 44 by 44 as it is drawn, after any scale;
///   - the seek row's label is inside the window, and nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// What the measurement says: at every size the app allows, with 2x text in both
/// languages, the six transport buttons are 44x44, 50x50, 68x68, 50x50, 44x44
/// and 48x48. The FittedBox never had to shrink anything, so the silent-shrink
/// risk this file was written for does not occur at these sizes. It would occur
/// at a window narrower than the smallest one the app allows, which is why the
/// smallest case here is the medium floor at 420x600.
///
/// One plant: the shuffle button's density back to VisualDensity.compact, the
/// value gxCompact exists to replace. All four cases fail with "Shuffle (S)
/// 40.0x40.0" - 40 by 40, the number that comment in gx_button.dart warns about.
/// The size check is live.
///
/// Scoping note: the first draft measured every GxIconButton on the page and
/// failed - not on the transport, but on the queue row's Track actions button,
/// which measures 44x40 in every case. That is a real finding about the row and
/// it is not this file's subject: the buttons are told apart by the transport's
/// declared keyboard slots, and the row's own target is measured separately.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
    (const Size(420, 600), GxLang.en),
  ]) {
    testWidgets('every transport button measures 44 at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} with 2x text in ${c.$2.name}', (tester) async {
      GxL10n.lang = c.$2;
      tester.view.physicalSize = c.$1;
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
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(20, 0.01),
          reason: 'the 2x scale never arrived: $arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      // The transport only: the page draws other icon buttons (the queue rows
      // carry their own actions button), and measuring those here would report
      // a different defect in a file about this one. The transport's buttons
      // declare their place in the keyboard order, which is what identifies
      // them.
      final buttons = find
          .byWidgetPredicate((w) =>
              w is GxIconButton &&
              w.traversalOrder != null &&
              w.traversalOrder! >= FocusSlots.transportBase &&
              w.traversalOrder! < FocusSlots.transportBase + 100)
          .evaluate()
          .toList();
      final sizes = <String>[];
      final small = <String>[];
      final outside = <String>[];
      for (final e in buttons) {
        final w = e.widget as GxIconButton;
        final r = tester.getRect(find.byWidget(w));
        sizes.add('${r.width.toStringAsFixed(0)}x'
            '${r.height.toStringAsFixed(0)}');
        if (r.width < 44 - 0.5 || r.height < 44 - 0.5) {
          small.add('${w.tooltip} ${r.width.toStringAsFixed(1)}x'
              '${r.height.toStringAsFixed(1)}');
        }
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('${w.tooltip} ${r.left.toStringAsFixed(0)},'
              '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
              '${r.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('transport ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: ${buttons.length} buttons [${sizes.join(" ")}], '
          '${small.length} under 44, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(buttons.length, greaterThan(5),
          reason: 'only ${buttons.length} buttons drawn: the transport is not '
              'on screen');
      expect(small, isEmpty,
          reason: 'these buttons are under the 44 the app declares: '
              '${small.join("; ")}');
      expect(outside, isEmpty,
          reason: 'these buttons are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the page overflowed at 2x');
    });
  }
}
