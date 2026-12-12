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
/// Thresholds, named first, in every case: at least two labels are drawn, no
/// label needs more height than it has, and no label sits outside the row
/// vertically. There is no horizontal check: a horizontal list clips the chips
/// past its edge, and a chip half past the edge is the row working.
///
/// Two plants, and what each proved: the header's height 52 -> 20 fails all
/// three cases with "needs 34.0, has 5.0" - the labels are squeezed to nothing.
/// The earlier plant, the child's own 44 -> 20, moved nothing at all, which is
/// the finding this file records.
Future<void> openSheet(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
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
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0),
    (const Size(420, 820), 2.0),
    (const Size(1200, 800), 2.0),
  ]) {
    testWidgets('the smart chip labels are not clipped at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text',
        (tester) async {
      await openSheet(tester, c.$1, c.$2);

      final bar = find.byKey(const ValueKey('smart-chips'));
      expect(bar, findsOneWidget, reason: 'the chip row is not drawn');
      final barRect = tester.getRect(bar);
      final labels = find.descendant(of: bar, matching: find.byType(Text));
      final clipped = <String>[];
      // No horizontal check: a horizontal list clips the chips past its edge,
      // and a chip half past the edge is the row working, not a defect.
      final outside = <String>[];
      final heights = <String>[];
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
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('chip labels ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: ${heights.length} labels [${heights.join("/")}], '
          'bar ${barRect.height.toStringAsFixed(0)} tall, '
          '${clipped.length} clipped, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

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
