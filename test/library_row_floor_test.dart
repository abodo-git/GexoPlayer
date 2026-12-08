// ignore_for_file: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/bidi_text.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The title is what a library row exists for. This asserts, on the real
/// LibraryPage rows (search results use the same rows), that the title box
/// never falls under the floor at any width, in both favourite states, and
/// that the favourite action stays reachable from the overflow when the heart
/// is hidden. Measurements print as ROW lines. The plant measures the old
/// three-control trailing group with the same helper and must fall under.
const floor = 90.0;

GxLibrary lib() {
  final l = GxLibrary();
  for (final (path, title) in [
    ('/m/a/1.mp3', 'Blue Hour'),
    ('/m/a/2.mp3', 'Amber'),
  ]) {
    l.entries[path] = GxEntry(
      path,
      title,
      artist: 'Gexo Quartet',
      album: 'Tone Poems',
      durationMs: 221000,
    );
  }
  l.favorites.add('/m/a/2.mp3');
  return l;
}

void main() {
  setUpAll(loadTestFonts);

  Finder tile(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(ListTile)).first;

  double titleWidth(WidgetTester tester, String title) => tester
      .getSize(
        find.descendant(of: tile(title), matching: find.byType(UserText)).first,
      )
      .width;

  Future<void> open(WidgetTester tester, double w) async {
    tester.view.physicalSize = Size(w, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib(),
          palette: modernPalette,
          coverLoader: (_) async => null,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Gexo');
    await tester.pumpAndSettle();
  }

  for (final w in [320.0, 280.0, 260.0, 200.0]) {
    testWidgets('title box at ${w.toInt()} wide is at or above the floor, '
        'and favourite is reachable', (tester) async {
      await open(tester, w);
      final fav = titleWidth(tester, 'Amber');
      final plain = titleWidth(tester, 'Blue Hour');
      final heartOnFav = find
          .descendant(of: tile('Amber'), matching: find.byIcon(Icons.favorite))
          .evaluate()
          .length;
      final heartOnPlain = find
          .descendant(
            of: tile('Blue Hour'),
            matching: find.byIcon(Icons.favorite_border),
          )
          .evaluate()
          .length;
      final durOnFav = find
          .descendant(of: tile('Amber'), matching: find.text('3:41'))
          .evaluate()
          .length;
      debugPrint(
        'ROW w=${w.toInt()} favourited title=$fav heart=$heartOnFav '
        'duration=$durOnFav | unfavourited title=$plain heart=$heartOnPlain',
      );
      expect(fav, greaterThanOrEqualTo(floor), reason: 'favourited title');
      expect(plain, greaterThanOrEqualTo(floor), reason: 'plain title');
      expect(heartOnPlain, 0, reason: 'unfavourited rows show no heart');
      // The overflow carries the favourite action in both states.
      await tester.tap(
        find.descendant(
          of: tile('Blue Hour'),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add favorite'), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: tile('Amber'),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Remove favorite'), findsOneWidget);
    });
  }

  testWidgets('plant: the old trailing group pushes the title under the '
      'floor at 200', (tester) async {
    tester.view.physicalSize = const Size(420, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 200,
              child: ListTile(
                dense: true,
                title: const UserText('Blue Hour', maxLines: 1),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('3:41', style: TextStyle(fontSize: 12)),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.favorite_border, size: 18),
                      onPressed: () {},
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.more_vert, size: 18),
                      itemBuilder: (_) => const [],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final w = tester.getSize(find.byType(UserText)).width;
    debugPrint('ROW PLANT old trailing at 200: title=$w (floor $floor)');
    expect(w, lessThan(floor), reason: 'the measurement cannot see a squeeze');
  });
}
