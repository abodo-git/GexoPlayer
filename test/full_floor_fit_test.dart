import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The full layout at its own floor, at 1x and at 2x.
///
/// The full layout declares 900x620 as its minimum and the window enforces it.
/// Below 1000 wide it is still one column, so this is the widest single-column
/// arrangement the app draws - the last place before the two-column layout takes
/// over.
///
/// Threshold, named first: at each case every control the page draws is fully
/// inside the window, nothing overflows, and the count of controls is above zero.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data: the page lays itself out from the window it is actually in,
/// and a fixed MediaQuery keeps reporting the size it was built with.
///
/// The plant tried here is the one that would matter: dropping the two-column
/// threshold from 1000 to 800 so the wide arrangement draws at 900. It moved
/// nothing - 20 controls, 0 outside, no overflow at either scale - so this file
/// is a guard against a control that lands outside the window, not a live
/// constraint. The wide arrangement itself is measured separately at 1200x800,
/// which is where it actually draws.
Future<void> openFull(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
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
    (const Size(900, 620), 1.0),
    (const Size(900, 620), 2.0),
  ]) {
    testWidgets('the full layout fits at its floor at ${c.$2}x text',
        (tester) async {
      await openFull(tester, c.$1, c.$2);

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
      print('full ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          '$measured controls, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the full layout drew no control to measure');
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the full layout overflowed at its own floor with ${c.$2}x '
              'text');
    });
  }
}
