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
/// Then the floor, 360x480 at 1x and 2x in both languages, where the wrap stopped
/// being the answer: at 2x the English chip words made the row two runs and the
/// second run took 50 pixels out of the queue below it - the English page running
/// out first while Arabic stayed on one run. The row now gives up its words before
/// it wraps: the chips keep their icons, their tap areas and a name in the tree,
/// and the row is one run of 46 at 2x in both languages. Each case asserts the row
/// is under 96 tall, which is two runs.
///
/// The plant for the one-run assertion is in test/queue_header_test.dart, where the
/// wrap was first measured: forcing the labels back on fails that case with "the
/// tools row is 96 tall at 360 wide at 2.0x en". It was tried here first and did
/// not fire, because this fixture never wrapped - the assertion was in the wrong
/// file, and it moved rather than being left passing.
///
/// Every case also asserts that each chip says its name to a screen reader, read
/// with find.bySemanticsLabel after tester.ensureSemantics. That check found a
/// real defect: the speed and sleep chips had their name in English and lost it in
/// Arabic, because in Arabic the chips draw their words, the words merged into the
/// chip's node, and the merge took the text - which sits under an ignoring pointer
/// and has no semantics of its own - leaving an empty label. Measured from the
/// page's own semantics tree: label "Playback speed" in English, empty in Arabic,
/// with the tooltip correct in both. The names are the chip's own node now, with
/// the pill's subtree excluded, and both languages report one node each.
///
/// Plant for that: excludeSemantics set back to false - all eight cases fail,
/// naming the two chips in whichever language they were measured ("Playback speed,
/// Sleep" in English, "سرعة التشغيل, نوم" in Arabic).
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
    // The floor. At 2x the chips' words did not fit in one run in English and the
    // row wrapped onto a second run, which cost the queue 50 pixels it needed for
    // its own row. The row now gives up its words before it wraps.
    (const Size(360, 480), 1.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    // The short axis at two widths the row had never been measured at: 420x480,
    // where the window is 60 wider than the floor and just as short, and
    // 1200x480, where the row sits in the wide layout's right column above a
    // queue that is also competing for the height.
    (const Size(420, 480), 2.0, GxLang.en),
    (const Size(420, 480), 2.0, GxLang.ar),
    (const Size(1200, 480), 2.0, GxLang.en),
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
      // One run, always: a second run is a row that takes its height out of the
      // queue below it. Measured on the wrap itself, so a row that grows is a
      // row this case sees.
      final wraps = find.descendant(
          of: find.byType(Scaffold), matching: find.byType(Wrap));
      final runHeights =
          wraps.evaluate().map((e) => tester.getRect(find.byWidget(e.widget)).height).toList();
      // ignore: avoid_print
      print('tools ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
          '${c.$3.name}: runs ${runHeights.map((h) => h.toStringAsFixed(0)).toList()}, '
          '${rects.length} chips, ${outside.length} outside, '
          '${overlaps.length} overlapping');
      for (final h in runHeights) {
        expect(h, lessThan(96),
            reason: 'the tools row is ${h.toStringAsFixed(0)} tall at '
                '${c.$1.width.toInt()} wide at ${c.$2}x ${c.$3.name}: that is '
                'more than one run of 44-tall chips, and the extra run comes '
                'out of the queue');
      }
      // With the words gone the icon is the whole chip, so the name has to be
      // somewhere a screen reader can find it.
      if (c.$2 == 2.0) {
        // The label is asserted on the widget that carries it, not on the
        // accessibility node: find.bySemanticsLabel found nothing here even with
        // semantics enabled, and a check that cannot see the node would be a
        // check that passes for the wrong reason. What this proves is that the
        // name is in the tree beside the icon; proving a screen reader reads it
        // is a separate measurement that has not been made.
        for (final name in [tr('Playback speed'), tr('Sleep')]) {
          final named = find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == name);
          expect(named, findsWidgets,
              reason: 'the chip whose word is gone carries no $name label');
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
      // Every chip says its name to a screen reader, in every case and in both
      // languages. This is not decoration: the chips lost their name in Arabic
      // and kept it in English, because the words drawn inside the chip in
      // Arabic merged into the chip's node and the merge took the text - which
      // sits under an ignoring pointer - leaving an empty label. The names are
      // the chip's own node now, with the pill's subtree excluded.
      final semantics = tester.ensureSemantics();
      final unnamed = <String>[];
      for (final name in [tr('Playback speed'), tr('Sleep'), tr('A-B loop')]) {
        if (find.bySemanticsLabel(name).evaluate().isEmpty) unnamed.add(name);
      }
      semantics.dispose();
      expect(unnamed, isEmpty,
          reason: 'these tools row chips say nothing to a screen reader at '
              '${c.$1.width.toInt()} wide at ${c.$2}x ${c.$3.name}: '
              '${unnamed.join(", ")}');
      expect(overflow, isNull,
          reason: 'the page overflowed with the tools row at ${c.$2}x');
    });
  }
}
