import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Every empty list says what it is and what to do next, with the control that
/// does it. These two are the ones the library can answer on the spot.
void main() {
  setUpAll(loadTestFonts);

  Future<void> pumpLib(WidgetTester tester, GxLibrary lib) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          coverLoader: (path) async => null,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
          onScan: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  GxLibrary filled() {
    final l = GxLibrary();
    l.entries['/m/a/1.mp3'] = GxEntry(
      '/m/a/1.mp3',
      'Blue Hour',
      artist: 'Gexo Quartet',
      album: 'Tone Poems',
      durationMs: 200000,
    );
    return l;
  }

  testWidgets('an empty library names itself and offers the way to fill it', (
    tester,
  ) async {
    await pumpLib(tester, GxLibrary());
    expect(find.text('Library is empty.'), findsOneWidget);
    expect(
      find.text('Add a folder of audio files to fill it.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('empty-scan')), findsOneWidget);
  });

  testWidgets('a search with no results offers to clear the search', (
    tester,
  ) async {
    await pumpLib(tester, filled());
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches that'), findsOneWidget);
    expect(
      find.text('Try a shorter word, or clear the search.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('empty-clear-search')));
    await tester.pumpAndSettle();
    // The field is empty again and the tabs are back, so the user is not left
    // staring at the same dead end.
    expect(find.text('Nothing matches that'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      isEmpty,
    );
    // Search mode with an empty field shows its prompt again, not a dead end.
    expect(
      find.text('Type to search titles, artists, albums and genres'),
      findsOneWidget,
    );
  });
}
