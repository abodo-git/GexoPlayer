import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

Color? painted(WidgetTester tester, Finder f) =>
    tester.renderObject<RenderParagraph>(f).text.style?.color;

GxLibrary demoLib() {
  final l = GxLibrary();
  void add(
    String path,
    String title,
    String artist,
    String album,
    int n,
    int sec,
  ) {
    l.entries[path] = GxEntry(
      path,
      title,
      artist: artist,
      album: album,
      trackNumber: n,
      durationMs: sec * 1000,
    );
  }

  add('/m/a/1.mp3', 'Blue Hour', 'Gexo Quartet', 'Tone Poems', 1, 221);
  add('/m/a/2.mp3', 'Amber', 'Gexo Quartet', 'Tone Poems', 2, 252);
  add('/m/b/1.mp3', 'Night Drive', 'Neon Harbor', 'After Dark', 1, 303);
  add('/m/b/2.mp3', 'Afterglow', 'Neon Harbor', 'After Dark', 2, 190);
  add('/m/c/1.flac', 'Solo', 'Alpha Trio', 'Singles', 1, 140);
  l.favorites.add('/m/a/2.mp3');
  l.played('/m/b/1.mp3');
  l.savePlaylist('Night shift', ['/m/b/1.mp3', '/m/b/2.mp3']);
  return l;
}

void main() {
  setUpAll(loadTestFonts);

  Future<GlobalKey> pumpLib(
    WidgetTester tester,
    GxLibrary lib, {
    List<List<GxTrack>>? played,
    List<List<GxTrack>>? added,
    List<List<GxTrack>>? next,
  }) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    final cover = File('test/fixtures/cover.png').readAsBytesSync();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LibraryPage(
            library: lib,
            palette: modernPalette,
            coverLoader: (path) async => path.contains('/a/') ? cover : null,
            onChanged: () {},
            onPlay: (t, s) async => played?.add([...t.skip(s)]),
            onAdd: (t) async => added?.add(t),
            onPlayNext: (t) async => next?.add(t),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    return key;
  }

  testWidgets('albums grid lists albums with artist and count', (tester) async {
    await pumpLib(tester, demoLib());
    expect(find.text('Tone Poems'), findsOneWidget);
    expect(find.text('After Dark'), findsOneWidget);
    // The card keeps a bare numeral: at three columns the inflected form
    // ellipsised. The artist row below carries the count as words.
    expect(find.text('Gexo Quartet'), findsOneWidget);
    expect(find.byIcon(Icons.music_note), findsNWidgets(3));
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '2 tracks',
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('opening an album and tapping Play all sends tracks in order', (
    tester,
  ) async {
    final played = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), played: played);
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    expect(find.text('Play all'), findsOneWidget);
    await tester.tap(find.text('Play all'));
    await tester.pumpAndSettle();
    expect(played.single.map((t) => t.title), ['Blue Hour', 'Amber']);
  });

  testWidgets('add to queue appends the album', (tester) async {
    final added = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), added: added);
    await tester.tap(find.text('After Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to queue'));
    await tester.pumpAndSettle();
    expect(added.single.map((t) => t.title), ['Night Drive', 'Afterglow']);
  });

  testWidgets('play next from a row menu and from a selection', (tester) async {
    final next = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), next: next);
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(tr('Song actions')).first);
    await tester.pumpAndSettle();
    final menuItem = find.widgetWithText(PopupMenuItem<String>, 'Play next');
    expect(menuItem, findsOneWidget);
    await tester.tap(menuItem);
    await tester.pumpAndSettle();
    expect(next.single.map((t) => t.title), ['Blue Hour']);

    // The selection bar offers it for several rows at once.
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amber'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(next.last.map((t) => t.title), ['Blue Hour', 'Amber']);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('long-press selects rows and adds several to the queue', (
    tester,
  ) async {
    final added = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), added: added);
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();

    expect(find.byType(Checkbox), findsNothing);
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(2));
    expect(find.text('Selected: 1'), findsOneWidget);
    expect(find.text('Play all'), findsNothing);

    await tester.tap(find.text('Amber'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: 2'), findsOneWidget);

    // Deselecting one row takes it back out of the count.
    await tester.tap(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: 1'), findsOneWidget);

    await tester.tap(find.text('Add to queue'));
    await tester.pumpAndSettle();
    expect(added.single.map((t) => t.title), ['Amber']);
    // The sheet closes after queueing, and nothing stays selected.
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Play all'), findsNothing);
    expect(find.text('Tone Poems'), findsWidgets);
  });

  testWidgets('Done leaves selection mode without queueing anything', (
    tester,
  ) async {
    final added = <List<GxTrack>>[];
    final played = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), added: added, played: played);
    await tester.tap(find.text('After Dark'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Night Drive'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: 1'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(added, isEmpty);
    expect(played, isEmpty);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('library-wide search finds tracks and plays from the results', (
    tester,
  ) async {
    final played = <List<GxTrack>>[];
    await pumpLib(tester, demoLib(), played: played);
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pumpAndSettle();
    expect(
      find.text('Type to search titles, artists, albums and genres'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'neon');
    await tester.pumpAndSettle();
    expect(find.text('2 results'), findsOneWidget);
    expect(find.text('Night Drive'), findsOneWidget);
    expect(find.text('Blue Hour'), findsNothing);

    await tester.tap(find.text('Night Drive'));
    await tester.pumpAndSettle();
    expect(played.single.map((t) => t.title), ['Night Drive', 'Afterglow']);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches that'), findsOneWidget);
  });

  testWidgets('artists, favorites, recent and playlists tabs', (tester) async {
    final played = <List<GxTrack>>[];
    final lib = demoLib();
    // The count comes from the index, not the disk, so the fixture says it the
    // way the app learns it: the engine found these two files gone.
    lib.noteMissing('/m/b/1.mp3');
    lib.noteMissing('/m/b/2.mp3');
    // A playlist whose second file is in the index but has no length yet: the
    // row must not print the sum of the ones it does know and call it the
    // playlist's length. The demo library is used as it is - one of its own
    // entries loses its length - so the tabs above see the same library.
    lib.entries['/m/a/1.mp3']!.durationMs = null;
    lib.savePlaylist('Half indexed', ['/m/a/1.mp3', '/m/a/2.mp3']);
    await pumpLib(tester, lib, played: played);
    await tester.tap(find.text('Genres'));
    await tester.pumpAndSettle();
    expect(find.textContaining('tracks'), findsWidgets);
    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Trio'), findsOneWidget);
    expect(find.text('1 album, 1 track'), findsOneWidget);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Amber'), findsOneWidget);
    expect(find.text('Solo'), findsNothing);
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(find.text('Night Drive'), findsOneWidget);
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(find.text('Night shift'), findsOneWidget);
    // The row keeps its count and says they are all missing.
    final row = find.ancestor(
      of: find.text('Night shift'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: row, matching: find.textContaining('all missing')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row,
        matching: find.textContaining(RegExp(r'^[0-9]+ tracks? \u00b7')),
      ),
      findsOneWidget,
    );
    final half = find.ancestor(
      of: find.text('Half indexed'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: half, matching: find.textContaining('2 tracks')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: half, matching: find.textContaining('\u00b7')),
      findsNothing,
      reason: 'a partial sum is not the playlist\'s length',
    );
  });

  testWidgets('the header says how many rows cannot play', (tester) async {
    // "Library tracks: 5" counted rows that cannot play. A library that shrank
    // and one that lost its drive read the same, and the difference is what the
    // person has to act on.
    final lib = demoLib();
    lib.noteMissing('/m/a/1.mp3');
    await pumpLib(tester, lib);
    expect(
      find.textContaining('${lib.length}'),
      findsWidgets,
      reason: 'the count is still there',
    );
    expect(find.textContaining('1 missing'), findsOneWidget);
    expect(lib.missingCount, 1);
  });

  testWidgets('favorite heart toggles the library', (tester) async {
    final lib = demoLib();
    await pumpLib(tester, lib);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Remove favorite')));
    await tester.pumpAndSettle();
    expect(lib.favorites, isEmpty);
  });

  testWidgets('adding to a playlist says where the tracks went', (
    tester,
  ) async {
    final lib = demoLib();
    await pumpLib(tester, lib);
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Song actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night shift'));
    await tester.pumpAndSettle();
    expect(find.textContaining('added to "Night shift"'), findsOneWidget);
  });

  testWidgets('a playlist whose tracks are all gone offers a way out', (
    tester,
  ) async {
    final lib = demoLib();
    // 'Gone too' is a path the index never had; Night shift's two rows are
    // indexed and flagged, which is how the app learns a file is gone. Both
    // read as missing, from one source.
    lib.noteMissing('/m/b/1.mp3');
    lib.noteMissing('/m/b/2.mp3');
    lib.savePlaylist('Gone too', ['/m/zzz/1.mp3']);
    await pumpLib(tester, lib);
    // The tab strip scrolls at 420 wide, so bring the last tab into view.
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(find.textContaining('all missing'), findsNWidgets(2));

    // Backing out keeps the playlist.
    await tester.tap(find.text('Night shift'));
    await tester.pumpAndSettle();
    expect(find.textContaining('None of these tracks'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(lib.playlistNamed('Night shift'), isNotNull);

    // Removing the missing tracks leaves it empty but present.
    await tester.tap(find.text('Night shift'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('all-missing-clear')));
    await tester.pumpAndSettle();
    expect(lib.playlistNamed('Night shift')!.paths, isEmpty);

    // Deleting takes the playlist away.
    await tester.tap(find.text('Gone too'));
    await tester.pumpAndSettle();
    // Both of these destroy something, so neither wears the accent fill that
    // means "press this, it is safe and it is what you want". Each names what
    // it acts on, and the bigger one goes last.
    final delete = find.byKey(const ValueKey('all-missing-delete'));
    final clear = find.byKey(const ValueKey('all-missing-clear'));
    expect(
      painted(tester, find.text('Delete the whole playlist')),
      modernPalette.dangerText,
    );
    expect(
      painted(tester, find.text('Remove the missing tracks')),
      modernPalette.dangerText,
    );
    expect(tester.widget(clear), isA<OutlinedButton>());
    expect(tester.widget(delete), isA<TextButton>());
    expect(
      tester.getCenter(delete).dx,
      greaterThan(tester.getCenter(clear).dx),
    );

    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(lib.playlistNamed('Gone too'), isNull);
  });

  testWidgets('empty library shows a hint', (tester) async {
    await pumpLib(tester, GxLibrary());
    expect(find.textContaining('Library is empty'), findsOneWidget);
  });

  testWidgets(
    'player: heart on now-playing marks favorite; menu opens the '
    'playlist library',
    (tester) async {
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final lib = GxLibrary();
      final tracks = demoTracks();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: tracks,
            initialLibrary: lib,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip(tr('Add favorite')));
      await tester.pump();
      expect(lib.favorites, {'/demo/blue_hour.mp3'});
      expect(find.byTooltip(tr('Remove favorite')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist library'));
      await tester.pumpAndSettle();
      // The item opens the playlist library - the sheet the chip opens - and
      // with nothing saved that sheet says so in its own words. The full
      // library page is a different room, reached from the queue, and this
      // used to be its menu entry.
      expect(find.text('No playlists yet'), findsOneWidget);
    },
  );

  final dir = Platform.environment['SHOTS_DIR'];
  testWidgets('screenshot library albums', (tester) async {
    final key = await pumpLib(tester, demoLib());
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'library_albums.png'));
  }, skip: dir == null);
  testWidgets('screenshot library album sheet', (tester) async {
    final key = await pumpLib(tester, demoLib());
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'library_album_sheet.png'));
  }, skip: dir == null);

  testWidgets('screenshot library row menu', (tester) async {
    final key = await pumpLib(tester, demoLib());
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Song actions')).first);
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'library_row_menu.png'));
  }, skip: dir == null);

  testWidgets('screenshot empty library', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LibraryPage(
            library: GxLibrary(),
            palette: modernPalette,
            onChanged: () {},
            onPlay: (t, s) async {},
            onAdd: (t) async {},
            onScan: () async => 'Scanning',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('empty-scan')), findsOneWidget);
    await savePng(tester, key, p.join(dir!, 'library_empty.png'));
  }, skip: dir == null);

  testWidgets('screenshot all-missing playlist', (tester) async {
    final lib = demoLib();
    final key = await pumpLib(tester, lib);
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night shift'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'all_missing_dialog.png'));
  }, skip: dir == null);

  testWidgets('screenshot library multi-select', (tester) async {
    final key = await pumpLib(tester, demoLib());
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amber'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'library_multiselect.png'));
  }, skip: dir == null);

  testWidgets('screenshot library search', (tester) async {
    final key = await pumpLib(tester, demoLib());
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'neon');
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'library_search.png'));
  }, skip: dir == null);

  testWidgets('deleting an all-missing playlist can be undone', (tester) async {
    final lib = demoLib();
    lib.savePlaylist('Gone too', ['/m/zzz/1.mp3']);
    await pumpLib(tester, lib);
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gone too'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('all-missing-delete')));
    await tester.pumpAndSettle();
    expect(lib.playlistNamed('Gone too'), isNull);
    // The dialog has closed, so the toast is not behind a barrier.
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(lib.playlistNamed('Gone too'), isNotNull);
  });

  testWidgets('removing tracks from the library says what happens and undoes', (
    tester,
  ) async {
    final lib = demoLib();
    lib.favorites.add('/m/a/1.mp3');
    lib.played('/m/a/1.mp3');
    lib.savePlaylist('Night shift', ['/m/a/1.mp3']);
    await pumpLib(tester, lib);
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lib-forget')));
    await tester.pumpAndSettle();
    // The dialog says what will happen, in words, not "delete?".
    expect(find.textContaining('keeps the row'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lib-forget-confirm')));
    await tester.pumpAndSettle();
    expect(lib.entries['/m/a/1.mp3'], isNull);
    expect(lib.favorites, isNot(contains('/m/a/1.mp3')));
    expect(lib.recent, isNot(contains('/m/a/1.mp3')));
    // The playlist keeps the row, which now reads as missing.
    expect(lib.playlistNamed('Night shift')!.paths, ['/m/a/1.mp3']);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(lib.entries['/m/a/1.mp3'], isNotNull);
    expect(lib.favorites, contains('/m/a/1.mp3'));
    expect(lib.recent, contains('/m/a/1.mp3'));
  });
}
