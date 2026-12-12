import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The queue at the worst two sizes: can a thumb reach the last row?
///
/// Every property so far has measured a control's box. This one asks a question
/// a box cannot answer: with a large text setting and with the window at its
/// floor, does the list actually scroll to its last row, and is each row still
/// tall enough for a thumb once it gets there. A row can be perfectly drawn and
/// still be unreachable, which is the failure a person reports as "the last
/// track cannot be selected".
///
/// The threshold, named first: at 2x on a 420 wide window and at the 360x480
/// floor, dragging the queue to its end brings the last row fully inside the
/// list, and every row it passes is at least 44 tall. The count of rows reached
/// fails at zero.
///
/// The plant is inside each case: before any drag the last row must NOT be
/// visible. If it is, the drag proves nothing and the case says so.

GxTrack tk(String path, String title) => GxTrack(path, title)
  ..duration = const Duration(seconds: 60)
  ..metaLoaded = true;

Finder queueRow(String title) => find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.text(title),
    );

Future<void> pumpAt(
  WidgetTester tester, {
  required Size size,
  required double scale,
  int tracks = 30,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
      child: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: [
          for (var i = 0; i < tracks; i++) tk('/m/$i.mp3', 'Track ${i + 1}'),
        ],
      ),
    ),
  ));
  await tester.pump();
  await tester.pumpAndSettle();
}

/// Drag the queue to its end, and report the rows it drew on the way.
Future<({bool reached, int rows, double shortest})> scrollToEnd(
  WidgetTester tester,
  String lastTitle,
) async {
  final list = find.byType(ReorderableListView);
  var shortest = double.infinity;
  final seen = <String>{};
  for (var i = 0; i < 40; i++) {
    for (final element in find
        .byType(ListTile)
        .evaluate()
        .where((e) => find
            .ancestor(of: find.byWidget(e.widget), matching: list)
            .evaluate()
            .isNotEmpty)) {
      final rect = tester.getRect(find.byWidget(element.widget));
      if (rect.height > 0 && rect.height < shortest) shortest = rect.height;
    }
    for (final t in find.byType(Text).evaluate()) {
      final d = (t.widget as Text).data;
      if (d != null && d.startsWith('Track ')) seen.add(d);
    }
    if (queueRow(lastTitle).evaluate().isNotEmpty) {
      final r = tester.getRect(queueRow(lastTitle));
      final l = tester.getRect(list);
      if (r.top >= l.top - 0.5 && r.bottom <= l.bottom + 0.5) {
        return (reached: true, rows: seen.length, shortest: shortest);
      }
    }
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  return (reached: false, rows: seen.length, shortest: shortest);
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (name: '2x', size: const Size(420, 820), scale: 2.0),
    (name: 'the floor', size: const Size(360, 480), scale: 1.0),
  ]) {
    testWidgets('the queue scrolls to its last row at ${c.name}', (
      tester,
    ) async {
      GxL10n.lang = GxLang.en;
      await pumpAt(tester, size: c.size, scale: c.scale);

      // The plant: if the last row is on screen before anything is dragged,
      // the drag below proves nothing about scrolling.
      expect(queueRow('Track 30'), findsNothing,
          reason: 'the last row is already visible at ${c.name}, so this case '
              'would pass without scrolling at all');

      final r = await scrollToEnd(tester, 'Track 30');
      // ignore: avoid_print
      print('${c.name}: reached ${r.reached}, ${r.rows} rows seen, '
          'shortest row ${r.shortest.toStringAsFixed(1)}');

      expect(r.rows, greaterThan(0),
          reason: 'the walk over the queue saw no rows at all at ${c.name}');
      expect(r.reached, isTrue,
          reason: 'the queue cannot be dragged to its last row at ${c.name} - '
              'the row is drawn but a thumb cannot get to it');
      expect(r.shortest, greaterThanOrEqualTo(44.0),
          reason: 'the shortest queue row at ${c.name} is '
              '${r.shortest.toStringAsFixed(1)} tall, under the 44 a thumb '
              'needs');
      expect(tester.takeException(), isNull,
          reason: 'the queue overflowed at ${c.name}');
    });
  }
}
