import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The selection bar at 2x at the full layout's own floor and in the wide split,
/// in both languages.
///
/// The bar appears above the queue while tracks are selected, and it is a Wrap:
/// its own labels wrap instead of overflowing, which means it grows in height
/// as the text grows. It is the last row in the body's column, so every pixel it
/// takes comes out of the queue above it - and at 2x in Arabic its labels are
/// the longest they get.
///
/// Thresholds, named first, in every case:
///   - selection starts, and the bar reports two selected;
///   - every control in the bar is fully inside the window;
///   - the queue still has height after the bar took its share: a list with no
///     room left is a selection you cannot add to;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Two plants, and what each proved:
///   - the bar's Wrap replaced by a Row, so its labels cannot wrap: nothing
///     moved. At these widths the four items fit on one line even at 2x in
///     Arabic, so this file says nothing about the wrap. It is recorded here
///     rather than left as an implied guarantee.
///   - the bar given a fixed 600 height: all four cases fail with "A RenderFlex
///     overflowed" - 66 pixels at 1200x800, 358 at 900x620. That proves the
///     overflow check is live. The queue-height check was not what fired: the
///     list was squeezed but not to zero, so that one still has no plant.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  // The sizes are the ones the app actually allows: 900x620 is the full
  // layout's own floor (one column), 1200x800 is the wide split. A window below
  // the floor is not a case the app can be in, and measuring one says nothing
  // about it - at 360x480 in full mode the queue has no room left at all and no
  // row is drawn, which is not a selection bar defect.
  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(1200, 800), GxLang.ar),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
  ]) {
    testWidgets('the selection bar fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at 2x in ${c.$2.name}', (tester) async {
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

      await tester.longPress(find.text('Gexo Quartet - Blue Hour'));
      await tester.pump();
      expect(find.textContaining(tr('Selected')), findsOneWidget,
          reason: 'the long press did not start selection');
      await tester.tap(find.text('Alpha Trio - Amber'));
      await tester.pumpAndSettle();
      expect(find.textContaining(tr('Selected')), findsOneWidget);

      final window = Offset.zero & c.$1;
      final controls = <(String, Finder)>[
        ('Move to top', find.widgetWithText(TextButton, tr('Move to top'))),
        ('Remove', find.widgetWithText(TextButton, tr('Remove'))),
        ('Done', find.widgetWithText(TextButton, tr('Done'))),
      ];
      final outside = <String>[];
      var measured = 0;
      for (final c2 in controls) {
        if (c2.$2.evaluate().isEmpty) {
          outside.add('missing: ${c2.$1}');
          continue;
        }
        final r = tester.getRect(c2.$2.first);
        measured++;
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('${c2.$1} '
              '${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}..'
              '${r.right.toStringAsFixed(0)},${r.bottom.toStringAsFixed(0)}');
        }
      }
      final list = find.byType(ReorderableListView);
      final listHeight =
          list.evaluate().isEmpty ? 0.0 : tester.getRect(list).height;
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('selection bar ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: $measured controls, queue '
          '${listHeight.toStringAsFixed(0)} tall, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(measured, controls.length,
          reason: 'the bar did not draw all its controls');
      expect(outside, isEmpty,
          reason: 'these bar controls are outside the window: '
              '${outside.join("; ")}');
      expect(listHeight, greaterThan(0),
          reason: 'the queue has no height left once the bar took its share');
      expect(overflow, isNull,
          reason: 'the page overflowed with the selection bar at 2x');
    });
  }
}
