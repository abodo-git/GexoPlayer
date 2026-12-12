import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The mini player at the window's floor and at its own declared minimum.
///
/// The mini layout declares its own minimum as 560x300 and the window enforces
/// it, so those are the two cases that matter: its floor at 1x and at 2x, plus
/// its default size at 2x. A 360x480 mini window is not a configuration a user
/// can reach - the frame's minimum for the mode is 560 wide - which is why the
/// app's own 360x480 floor is measured by test/window_floor_test.dart on the
/// layout the app actually draws there.
///
/// Threshold, named first: at each case every control the mini player draws is
/// fully inside the window, nothing overflows, and the count of controls is above
/// zero.
Future<void> openMini(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  // Open roomy, switch to the mini layout, then resize to the case. The page
  // picks its layout from its saved mode, not from the window's shape: pumping
  // straight into 560x300 drew the full layout squeezed into 300 tall, which is
  // not the configuration this file is about and not one the app promises.
  tester.view.physicalSize = const Size(760, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(
        size: const Size(760, 600), textScaler: TextScaler.linear(scale)),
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
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('mini-toggle')));
  await tester.pumpAndSettle();
  tester.view.physicalSize = size;
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(560, 300), 1.0),
    (const Size(560, 300), 2.0),
    (const Size(760, 410), 2.0),
  ]) {
    testWidgets('the mini player fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openMini(tester, c.$1, c.$2);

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
        final name = w is GxIconButton ? 'icon:${w.tooltip}' : w.runtimeType.toString();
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
      print('mini ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          '$measured controls, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the mini player drew no control to measure');
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the mini player overflowed at ${c.$1.width.toInt()}x'
              '${c.$1.height.toInt()} at ${c.$2}x text');
    });
  }
}
