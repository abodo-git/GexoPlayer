import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// onReorderItem reports the index the dragged row ends at, already adjusted for
/// that row's removal. The callback it replaced reported an insertion point that
/// needed a decrement when the row moved down, and a migration that keeps the
/// decrement moves every downward drag one row short - which is the one mistake
/// this file exists to catch.
void main() {
  setUpAll(loadTestFonts);

  GxTrack tk(String path, String title) => GxTrack(path, title)
    ..duration = const Duration(seconds: 60)
    ..metaLoaded = true;

  Future<void> pumpPlayer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            tk('/m/a.mp3', 'Alpha'),
            tk('/m/b.mp3', 'Beta'),
            tk('/m/c.mp3', 'Gamma'),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  Finder queueRow(String title) => find.descendant(
    of: find.byType(ReorderableListView),
    matching: find.text(title),
  );

  double topOf(WidgetTester tester, String title) =>
      tester.getRect(queueRow(title)).top;

  testWidgets('a row moved down lands on the index it was dropped at', (
    tester,
  ) async {
    await pumpPlayer(tester);
    expect(topOf(tester, 'Alpha'), lessThan(topOf(tester, 'Beta')));

    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    // The documented contract for a downward drag: 0 to 2 is the final index.
    list.onReorderItem!(0, 2);
    await tester.pump();

    // Alpha is last. With the old decrement still in the handler it would sit
    // between Beta and Gamma, which is where a one-row-short drop looks.
    expect(topOf(tester, 'Alpha'), greaterThan(topOf(tester, 'Gamma')));
    expect(topOf(tester, 'Beta'), lessThan(topOf(tester, 'Gamma')));
  });

  testWidgets('a row moved up lands on the index it was dropped at', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(2, 0);
    await tester.pump();

    expect(topOf(tester, 'Gamma'), lessThan(topOf(tester, 'Alpha')));
    expect(topOf(tester, 'Alpha'), lessThan(topOf(tester, 'Beta')));
  });
}
