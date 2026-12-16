import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The smart chips' labels at 2x: is a label cut off by the row it sits in?
///
/// The existing chip test asks whether each chip is inside the sheet and
/// reachable. It cannot see a label cut in half by the row it sits in, because
/// the row is what it measures against. This asks the other question: does each
/// label need more height than the row gives it?
///
/// The row's height comes from the pinned header's own height, not from any
/// widget inside it: a tight constraint from the header wins over a height set
/// on a child. That was worth knowing the hard way - a first attempt set the
/// child's height to 20 and nothing moved, which is how the real box was found.
///
/// Thresholds, named first, in every case: at least two labels are drawn, and no
/// label needs more height than it has. There is no horizontal check: a
/// horizontal list clips the chips past its edge, and a chip half past the edge
/// is the row working.
///
/// Three plants, and what each proved: the header's height 52 -> 20 fails all
/// six cases - the labels come out 5 tall in a 19-tall row, reported as clipped
/// in every one. The modal's own reading direction forced to LTR fails exactly
/// the three Arabic cases, on the RTL guard, and leaves the English ones green,
/// so the Arabic cases are measuring a mirrored row and not a second copy of the
/// English one. The earliest plant, the child's own 44 -> 20, moved nothing at
/// all, which is the finding this file records.
///
/// The Arabic cases at 2x ask the same question of longer labels in a mirrored
/// row. They also guard the two ways such a case can measure the wrong thing and
/// still pass: the sheet has to come out RTL and at least one label in Arabic.
///
/// A third check was written and taken back out: whether the chip's own pill -
/// border and 6px of vertical padding included - stays inside the row. It cannot
/// fail. The plant for it, the chip's vertical padding 6 -> 10, was expected to
/// push a 54-tall pill out of a 51-tall row; instead the row's tight height
/// clamped the pill to 51 and the extra padding came out of the label, which
/// shrank from 34 to 29 and was reported as clipped. So the pill is not a thing
/// that can leave the row, and the check would have been a guarantee that never
/// fires. What it measured is worth keeping in the print: at 2x the pill is 48
/// in a 51 row, three pixels of slack, which is where that squeeze starts.
Future<void> openSheet(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
  }
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        initialLibrary: lib,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('plmenu-library')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(1200, 800), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the smart chip labels are not clipped at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text in '
        '$lang', (tester) async {
      await openSheet(tester, c.$1, c.$2, c.$3);

      // The scale has to be the sheet's own, not the page's: the sheet is built
      // by the navigator above home, so a scaler that never reached it would
      // make a 2x case a 1x case that passes.
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final bar = find.byKey(const ValueKey('smart-chips'));
      expect(bar, findsOneWidget, reason: 'the chip row is not drawn');
      final barRect = tester.getRect(bar);
      if (c.$3 == GxLang.ar) {
        // Two guards on the Arabic cases: a row that quietly stayed LTR, or a
        // label that quietly stayed English, would measure the wrong thing and
        // still pass everything below.
        expect(Directionality.of(tester.element(bar)), TextDirection.rtl,
            reason: 'the sheet is LTR in Arabic, so this case measures the '
                'English row');
        final arabic = find
            .descendant(of: bar, matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty,
            reason: 'no chip label came out in Arabic');
      }
      final labels = find.descendant(of: bar, matching: find.byType(Text));
      final clipped = <String>[];
      final heights = <String>[];
      // No horizontal check: a horizontal list clips the chips past its edge,
      // and a chip half past the edge is the row working, not a defect.
      for (final e in labels.evaluate()) {
        final w = e.widget as Text;
        final r = tester.getRect(find.byWidget(w));
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        heights.add(r.height.toStringAsFixed(0));
        if (need > rb.size.height + 0.5) {
          clipped.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
        if (r.top < barRect.top - 0.5 || r.bottom > barRect.bottom + 0.5) {
          clipped.add('"${w.data}" ${r.top.toStringAsFixed(1)}..'
              '${r.bottom.toStringAsFixed(1)} in a bar '
              '${barRect.top.toStringAsFixed(1)}..'
              '${barRect.bottom.toStringAsFixed(1)}');
        }
      }
      // The pill around the label, for the record rather than as a check: the
      // row's tight height clamps it, so it cannot leave the row. See the note
      // above.
      final chips = find.descendant(
        of: bar,
        matching: find.byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('smart-')),
      );
      final pills = <String>[];
      for (final e in chips.evaluate()) {
        pills.add(tester.getRect(find.byWidget(e.widget)).height
            .toStringAsFixed(0));
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('chip labels ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: ${heights.length} labels [${heights.join("/")}], '
          'pills [${pills.join("/")}], bar ${barRect.height.toStringAsFixed(0)} '
          'tall, ${clipped.length} clipped, overflow ${overflow ?? "none"}');

      // The row is a horizontal list: only the chips that fit are built, so the
      // count is a floor, not the number the app declares.
      expect(heights.length, greaterThanOrEqualTo(2),
          reason: 'only ${heights.length} chip labels were drawn');
      expect(clipped, isEmpty,
          reason: 'these labels are cut off by the box they sit in: '
              '${clipped.join("; ")}');
      expect(overflow, isNull, reason: 'the sheet overflowed at ${c.$2}x');
    });
  }
}
