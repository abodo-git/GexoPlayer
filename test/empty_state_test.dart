import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/empty_state.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:gexoplayer/core/strings.dart';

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

  testWidgets('a library with a playlist and no tracks is not seven blank tabs',
      (tester) async {
    // A playlist and a track are not the same emptiness. The library-empty
    // state asked "is the library empty" and a playlist made it answer no, so
    // the guard asked the question next to the one that mattered and the four
    // grouping tabs drew nothing at all - what a person sees after deleting
    // their files, or after a restore that brought the playlists and not the
    // music.
    final lib = GxLibrary()..createPlaylist('Morning', paths: [], id: 'pl-a');
    await pumpLib(tester, lib);
    for (final tab in ['Albums', 'Artists', 'Genres', 'Folders']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('no-tracks-scan')),
        findsOneWidget,
        reason: 'the $tab tab says what is missing and offers the way to fill it',
      );
    }
    debugPrint('EMPTY tabs: '
        '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().take(12).join(' | ')}');
  });

  testWidgets('the last tab can be brought into view at the narrowest width', (
    tester,
  ) async {
    // The property, not one tab: every tab that exists in the code can be
    // reached and switched at the narrowest width the app supports. A tab that
    // is in the strip and out of reach is the same shape as a list that draws
    // nothing - present in the code, absent in the hand.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          library: filled(),
          palette: modernPalette,
          coverLoader: (path) async => null,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onScan: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final last = find.widgetWithText(Tab, tr('Playlists'));
    expect(last, findsOneWidget);
    final before = tester.getRect(last);
    expect(
      before.right,
      greaterThan(360),
      reason: 'at 360 wide the last tab starts out past the edge, which is why '
          'a tap on the label alone lands nowhere',
    );
    // The distance is today's fact about this many tabs at this width: an extra
    // tab pushes the last one further out and this drag stops reaching, which
    // fails here for the right reason.
    // Enough to bring the tab's centre clear of the edge, not only its right
    // edge inside: a tap whose point sits on the strip's clip does not land.
    final drag = before.right - 360 + 60;
    await tester.drag(find.byType(TabBar), Offset(-drag, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(last).right,
      lessThanOrEqualTo(360),
      reason: 'the strip brought it inside the window',
    );
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No saved playlists'),
      findsOneWidget,
      reason: 'and it switches to the tab that was out of reach',
    );
  });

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
    await tester.tap(find.byTooltip(tr('Search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches that'), findsOneWidget);
    expect(
      find.text('Try a shorter word.'),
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

  test('the empty-state icon is legible, not decoration', () {
    // Measured on a render once: the icon stroke sat at 2.49:1, below the 3:1
    // floor for a meaningful graphic. It explains the screen, so it has to be
    // readable on every surface an empty state can sit on.
    for (final m in GxThemeMode.values) {
      final p = paletteFor(m);
      final tone = quietTone(p.text, [
        p.windowBg,
        p.panelBg,
        p.playlistBg,
      ], min: 3.0);
      for (final bg in [p.windowBg, p.panelBg, p.playlistBg]) {
        expect(
          contrastRatio(Color.alphaBlend(tone, bg), bg),
          greaterThanOrEqualTo(3.0),
          reason: '${p.name} empty-state icon on $bg',
        );
      }
    }
    expect(GxEmptyState, isNotNull);
  });

  testWidgets('the queue filter with no match offers to clear itself', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip(tr('Search (Ctrl+F)')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches that'), findsOneWidget);
    expect(
      find.text('Try a shorter word.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('queue-clear-search')));
    await tester.pumpAndSettle();
    // The rows are back.
    expect(find.text('Nothing matches that'), findsNothing);
    expect(find.text('Blue Hour'), findsWidgets);
  });

  testWidgets('a playlist with nothing in it says so in the same words', (
    tester,
  ) async {
    final lib = GxLibrary();
    lib.entries['/m/a/1.mp3'] = GxEntry('/m/a/1.mp3', 'Blue Hour');
    lib.createPlaylist('Morning', paths: const [], id: 'p1');
    await pumpLib(tester, lib);
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('lib-pl-p1')),
        matching: find.text('Empty playlist'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('favorites with nothing in them says how to fill it', (
    tester,
  ) async {
    await pumpLib(tester, filled());
    await tester.ensureVisible(find.text('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('No favorites yet.'), findsOneWidget);
    expect(
      find.text('Open a track\'s menu, choose Add favorite, and it lands here.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });

  testWidgets('an album with one track opens a short sheet, not a panel', (
    tester,
  ) async {
    await pumpLib(tester, filled());
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    expect(find.text('Blue Hour'), findsOneWidget);
    expect(find.text('Play all'), findsOneWidget);
    final sheet = tester.getRect(find.byType(BottomSheet));
    expect(sheet.height, lessThan(820 * 0.45));
    expect(sheet.bottom, 820);
  });
}
