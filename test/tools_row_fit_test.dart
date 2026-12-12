import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The tools row - speed, sleep, A-B - at 2x, in the wide split and at the full
/// floor, in both languages.
///
/// The row sits in the scaffold's bottom bar, below the seek row and above the
/// transport, and it spans the whole window in the wide layout even though the
/// queue above it does not. Its three chips are a Wrap, so they wrap instead of
/// overflowing, which means the row grows taller as the text grows and takes its
/// height out of the body. It had never been measured at 2x.
///
/// Thresholds, named first, in every case:
///   - all three chips are drawn;
///   - each chip is fully inside the window, and no two chips overlap - a chip
///     that wrapped on top of its neighbour is a chip that cannot be tapped;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Two plants, and what each proved:
///   - the chips' horizontal padding 10 -> 200, the wrap left alone: nothing
///     moved. The wrap absorbed it, the row grew a run taller, the body gave up
///     the height and no chip left the window. That is the wrap doing its job,
///     and it is why the next plant had to take the wrap away to fail.
///   - the same padding with the Wrap replaced by a Row: all five cases fail,
///     with one or two chips outside the window and "A RenderFlex overflowed"
///     between 137 and 498 pixels. The outside-window and overflow checks are
///     live.
///
/// The overlap check has no plant: a Wrap lays its children out side by side or
/// on a new run, so it cannot produce the overlap the check looks for. It is
/// kept as a guard against the row being rewritten as a stack or a Positioned
/// layout, and it is named here rather than counted as covered.
const List<int> slots = [
  FocusSlots.playerControlSpeed,
  FocusSlots.playerControlSleep,
  FocusSlots.playerControlLoop,
];

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(1200, 800), 1.0, GxLang.en),
    (const Size(1200, 800), 2.0, GxLang.en),
    (const Size(1200, 800), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.en),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the tools row holds at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x in ${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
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
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      final rects = <int, Rect>{};
      final missing = <int>[];
      for (final slot in slots) {
        final f = find.byWidgetPredicate(
            (w) => w is GxFocusSlot && w.slot == slot);
        if (f.evaluate().isEmpty) {
          missing.add(slot);
          continue;
        }
        rects[slot] = tester.getRect(f.first);
      }
      final outside = <String>[];
      for (final e in rects.entries) {
        final r = e.value;
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('chip ${e.key} '
              '${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}..'
              '${r.right.toStringAsFixed(0)},${r.bottom.toStringAsFixed(0)}');
        }
      }
      final overlaps = <String>[];
      final keys = rects.keys.toList();
      for (var i = 0; i < keys.length; i++) {
        for (var j = i + 1; j < keys.length; j++) {
          final a = rects[keys[i]]!;
          final b = rects[keys[j]]!;
          if (a.overlaps(b)) {
            overlaps.add('chip ${keys[i]} and chip ${keys[j]}');
          }
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('tools row ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${rects.length} chips, heights '
          '${rects.values.map((r) => r.height.toStringAsFixed(0)).join("/")}, '
          '${outside.length} outside, ${overlaps.length} overlaps, '
          'overflow ${overflow ?? "none"}');

      expect(missing, isEmpty, reason: 'these chips were not drawn: $missing');
      expect(outside, isEmpty,
          reason: 'these chips are outside the window: ${outside.join("; ")}');
      expect(overlaps, isEmpty,
          reason: 'these chips overlap: ${overlaps.join("; ")}');
      expect(overflow, isNull,
          reason: 'the page overflowed with the tools row at ${c.$2}x');
    });
  }
}
