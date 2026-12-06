import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The queue used to have no controller at all: the playing row was marked, but
/// a track change left the listener looking at rows that had stopped playing.
void main() {
  setUpAll(loadTestFonts);

  GxTrack tk(String path, String title) => GxTrack(path, title)
    ..duration = const Duration(seconds: 60)
    ..metaLoaded = true;

  Future<void> pumpPlayer(WidgetTester tester, {int tracks = 40}) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            for (var i = 0; i < tracks; i++) tk('/m/$i.mp3', 'Track ${i + 1}'),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> next(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.tap(find.byTooltip('Next'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Rect queueRect(WidgetTester tester) =>
      tester.getRect(find.byType(ReorderableListView));

  /// The queue row for a title, not the big title on the now-playing display.
  Finder queueRow(String title) => find.descendant(
    of: find.byType(ReorderableListView),
    matching: find.text(title),
  );

  testWidgets('the scroll math and a rendered row agree on the pitch', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final first = tester.getRect(queueRow('Track 1'));
    final second = tester.getRect(queueRow('Track 2'));
    // _queueRowHeight in player_page is the number this pitch has to stay at.
    expect(second.top - first.top, closeTo(40, 0.5));
  });

  testWidgets('a track change far down the queue brings its row into view', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final list = queueRect(tester);
    expect(queueRow('Track 31'), findsNothing);
    await next(tester, 30);
    final r = tester.getRect(queueRow('Track 31'));
    expect(r.top, greaterThanOrEqualTo(list.top));
    expect(r.bottom, lessThanOrEqualTo(list.bottom));
    // And the row it started on is gone from the viewport.
    expect(queueRow('Track 1'), findsNothing);
  });

  testWidgets('a row that is already visible is left where it is', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final before = tester.getRect(queueRow('Track 1'));
    await next(tester, 2);
    // No scroll: the playing row moved down two rows inside the same viewport.
    expect(tester.getRect(queueRow('Track 1')), before);
    expect(queueRow('Track 3'), findsOneWidget);
  });

  testWidgets('a manual scroll suspends the reveal, then it resumes', (
    tester,
  ) async {
    await pumpPlayer(tester);
    // The user scrolls the queue himself.
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -120));
    await tester.pump();
    // Tracks change while he is looking at something else.
    await next(tester, 20);
    expect(queueRow('Track 21'), findsNothing);
    // Hands off for a few seconds and it lands on the playing row.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final list = queueRect(tester);
    final r = tester.getRect(queueRow('Track 21'));
    expect(r.top, greaterThanOrEqualTo(list.top));
    expect(r.bottom, lessThanOrEqualTo(list.bottom));
  });

  testWidgets('the playing row says so in the number slot', (tester) async {
    await pumpPlayer(tester);
    final list = find.byType(ReorderableListView);
    expect(
      find.descendant(of: list, matching: find.byIcon(Icons.play_arrow)),
      findsOneWidget,
    );
    // Row one carries the glyph instead of its number.
    expect(find.descendant(of: list, matching: find.text('1.')), findsNothing);
    await next(tester, 1);
    expect(
      find.descendant(of: list, matching: find.text('1.')),
      findsOneWidget,
    );
    expect(find.descendant(of: list, matching: find.text('2.')), findsNothing);
  });
}
