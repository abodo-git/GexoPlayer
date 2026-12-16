import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The queue inside the wide split, at 1x and at 2x text: can a thumb reach the
/// last row, and does it stay in its own column?
///
/// The wide layout gives the queue the narrower of its two columns - 820 of
/// 1200, less its own margins - and at 2x text every row is taller and every
/// label wider. Reach and row height were measured in a single column at the
/// window's floor; neither has been measured inside the split, which is the
/// arrangement a desktop actually draws.
///
/// Thresholds, named first, in both cases:
///   - the split is real: exactly one 380-wide SizedBox, so this cannot pass by
///     quietly drawing one column;
///   - before any drag the last track is NOT drawn - the plant inside the case,
///     without which the drag proves nothing;
///   - dragging the list to its end brings the last track fully inside the
///     list, and every row on the way is at least 44 tall;
///   - every row stays right of the pane's measured edge and inside the window,
///     and nothing overflows.
///
/// Rows are checked against the window and the pane seam, not against the
/// list's own viewport: a list lays its children out beyond the viewport and
/// clips them, so a row scrolled half out reports a rect above the list's top.
/// That rect is the child's, not what is painted, and measuring it as an
/// overflow was an instrument error here before it was anything in the app.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at the scale under test.
///
/// Three plants, each one firing a different assertion:
///   - the two columns swapped, so the queue draws on the left: both cases fail
///     the seam check (50 rows outside at 1x, 55 at 2x, all starting at x 13).
///   - NeverScrollableScrollPhysics on the queue list: both cases fail the reach
///     check - "never brought Track 30 inside the list" with 12 rows seen at 1x
///     and 9 at 2x.
///   - the row's minHeight 44 -> 20: the 1x case fails with a 40.0-tall row and
///     the 2x case still passes at 55, because at 2x the text sets the height.
///     That is why both scales are measured here and not only the larger one.
///
/// The seam check also caught its own instrument first: measuring rows against
/// the list's viewport reported rows scrolled half out as outside the list. A
/// list lays those children out beyond the viewport and clips them, so the rect
/// is the child's, not what is painted. The check is against the pane and the
/// window instead.
GxTrack tk(String path, String title) => GxTrack(path, title)
  ..duration = const Duration(seconds: 60)
  ..metaLoaded = true;

Finder queueRow(String title) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(title),
    );

const Size window = Size(1200, 800);
const double paneWidth = 380;
const int trackCount = 30;
const String lastTitle = 'Track $trackCount';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final scale in [1.0, 2.0]) {
    testWidgets('the last queue row is reachable in the wide split at '
        '${scale}x', (tester) async {
      GxL10n.lang = GxLang.en;
      tester.view.physicalSize = window;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            for (var i = 0; i < trackCount; i++)
              tk('/m/$i.mp3', 'Track ${i + 1}'),
          ],
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * scale, 0.01),
          reason: 'the ${scale}x scale never arrived: $arrived for a 10px unit');

      final panes = find
          .byWidgetPredicate((w) => w is SizedBox && w.width == paneWidth)
          .evaluate()
          .toList();
      expect(panes.length, 1,
          reason: 'expected exactly one $paneWidth-wide pane, found '
              '${panes.length}');
      final pane = tester.getRect(find.byWidget(panes.single.widget));

      final list = find.byType(ReorderableListView);
      expect(list.evaluate().length, 1,
          reason: 'the queue list is not on screen');

      // The plant inside the case: if the last row is already drawn, the drag
      // below would pass without proving that anything scrolled.
      expect(queueRow(lastTitle).evaluate(), isEmpty,
          reason: '$lastTitle is already drawn before any drag: the scroll '
              'below would prove nothing');

      var shortest = double.infinity;
      final seen = <String>{};
      var reached = false;
      final outside = <String>[];
      for (var i = 0; i < 40; i++) {
        final listRect = tester.getRect(list);
        for (final e in find
            .byType(ListTile)
            .evaluate()
            .where((e) => find
                .ancestor(of: find.byWidget(e.widget), matching: list)
                .evaluate()
                .isNotEmpty)) {
          final r = tester.getRect(find.byWidget(e.widget));
          if (r.height <= 0) continue;
          if (r.height < shortest) shortest = r.height;
          if (r.left < pane.right - 0.5 || r.right > window.width + 0.5) {
            outside.add('${r.left.toStringAsFixed(0)},'
                '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
                '${r.bottom.toStringAsFixed(0)}');
          }
        }
        for (final t in find.byType(Text).evaluate()) {
          final d = (t.widget as Text).data;
          if (d != null && d.startsWith('Track ')) seen.add(d);
        }
        if (queueRow(lastTitle).evaluate().isNotEmpty) {
          final r = tester.getRect(queueRow(lastTitle));
          if (r.top >= listRect.top - 0.5 &&
              r.bottom <= listRect.bottom + 0.5) {
            reached = true;
            break;
          }
        }
        await tester.drag(list, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('wide queue at ${scale}x: reached $reached, ${seen.length} rows '
          'seen, shortest ${shortest.toStringAsFixed(1)}, '
          '${outside.length} outside, overflow ${overflow ?? "none"}');

      expect(reached, isTrue,
          reason: 'dragging the queue to its end never brought $lastTitle '
              'inside the list (${seen.length} rows seen on the way)');
      expect(seen.length, greaterThan(1),
          reason: 'only ${seen.length} row labels were seen: the drag moved '
              'nothing');
      expect(shortest, greaterThanOrEqualTo(44),
          reason: 'the shortest row is ${shortest.toStringAsFixed(1)} tall, '
              'under the 44 a thumb target needs');
      expect(outside, isEmpty,
          reason: 'these rows left the right column or the window: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the wide split overflowed at ${scale}x with a full queue');
    });
  }
}
