import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

GxLibrary twoPlaylists() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  l.createPlaylist(
    'Morning',
    paths: ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  l.createPlaylist('Night', paths: ['/demo/night_drive.mp3'], id: 'pl-b');
  return l;
}

Future<GxLibrary> pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = twoPlaylists();
  await tester.pumpWidget(
    MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        initialLibrary: lib,
      ),
    ),
  );
  await tester.pump();
  return lib;
}

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('playlist-chip')));
  await tester.pumpAndSettle();
}

void main() {
  // The keyboard is global to the file: a test that fails with a key
  // held down would otherwise press it for every test after it.
  setUp(resetInputState);

  testWidgets('keyboard moves and removes the selected track', (tester) async {
    // Widget tests default to the host platform; pin this one to a phone.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    final morning = lib.playlistById('pl-a')!;

    // No keyboard hint on a touch device.
    expect(find.textContaining('Delete removes'), findsNothing);

    // The queue behind the sheet shows the same title, so pick the row
    // inside the editor by its key.
    await tester.tap(find.byKey(const ValueKey('edit-0-/demo/blue_hour.mp3')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await waitFor(
      tester,
      () => morning.paths.length == 2 &&
          morning.paths.first.endsWith('amber.flac'),
      reason: 'the ctrl+arrow move to reach the playlist',
    );
    expect(morning.paths, ['/demo/amber.flac', '/demo/blue_hour.mp3']);

    // The moved row stays selected, so Delete takes it out.
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await waitFor(
      tester,
      () => morning.paths.length == 1,
      reason: 'Delete to take the selected row out',
    );
    expect(morning.paths, ['/demo/amber.flac']);
  });

  testWidgets('editor mirrors in Arabic: handles lead on the right', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await pump(tester);
    await openSheet(tester);
    if (find.byTooltip(tr('Playlist actions')).evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -320));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tracks')));
    await tester.pumpAndSettle();

    final handle = tester.getCenter(find.byIcon(Icons.drag_handle).first);
    final remove = tester.getCenter(
      find.byIcon(Icons.remove_circle_outline).first,
    );
    final close = tester.getCenter(find.byIcon(Icons.close).first);
    final title = tester.getCenter(find.text('Morning'));

    // Leading controls sit on the right, trailing on the left, and the
    // header's close button moves to the left.
    expect(handle.dx, greaterThan(remove.dx));
    expect(close.dx, lessThan(title.dx));
    expect(
      Directionality.of(tester.element(find.text('Morning'))),
      TextDirection.rtl,
    );
  });

  final dir = Platform.environment['SHOTS_DIR'];
  testWidgets('screenshot playlist track editor', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: twoPlaylists(),
          ),
        ),
      ),
    );
    await tester.pump();
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'playlist_editor.png'));
  }, skip: dir == null);

  testWidgets('empty editor offers adding from the library or deleting', (
    tester,
  ) async {
    final lib = await pump(tester);
    final morning = lib.playlistById('pl-a')!;
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    // Empty it out with the row buttons.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
      await tester.pumpAndSettle();
    }
    expect(morning.paths, isEmpty);
    expect(find.text('Playlist is empty'), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-add')), findsOneWidget);

    // This entrance has no undo behind it, so it asks before it acts, and it
    // states the same promise the sheet's delete keeps: the list goes, the
    // tracks and the files stay.
    await tester.tap(find.byKey(const ValueKey('empty-delete')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Deleting a playlist removes the list, not the tracks or the files.',
      ),
      findsOneWidget,
    );
    expect(lib.playlistById('pl-a'), isNotNull,
        reason: 'nothing is deleted until the question is answered');

    // The question lives in a dialog frame, and backing out of it changes
    // nothing: the playlist and the editor are both still there.
    final question = find.ancestor(
      of: find.byKey(const ValueKey('empty-delete-confirm')),
      matching: find.byType(GxDialogFrame),
    );
    expect(question, findsOneWidget);
    await tester.tap(
      find.descendant(of: question, matching: find.text('Cancel')),
    );
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-a'), isNotNull);
    expect(find.text('Playlist is empty'), findsOneWidget);

    // Answering it deletes the list and closes the editor.
    await tester.tap(find.byKey(const ValueKey('empty-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('empty-delete-confirm')));
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-a'), isNull);
    expect(find.text('Playlist is empty'), findsNothing);
    expect(find.byKey(const ValueKey('empty-delete')), findsNothing);

    // The promise held: the tracks are still in the library, and the other
    // playlist still points at its own.
    expect(lib.entries.containsKey('/demo/blue_hour.mp3'), isTrue);
    expect(lib.entries.containsKey('/demo/amber.flac'), isTrue);
    expect(lib.playlistById('pl-b')!.paths, ['/demo/night_drive.mp3']);
  });

  testWidgets('keyboard hint appears where a keyboard is plausible', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    final hint = find.textContaining('Delete removes');
    expect(hint, findsOneWidget);
    // One line only, so it cannot push the rows down on a narrow window.
    final rp = tester.renderObject<RenderParagraph>(hint);
    expect(rp.size.height, lessThan(20));
  });

  testWidgets('screenshot empty playlist editor', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = twoPlaylists();
    lib.createPlaylist('Empty one', paths: [], id: 'pl-empty');
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
          ),
        ),
      ),
    );
    await tester.pump();
    await openSheet(tester);
    final pop = find.descendant(
      of: find.byKey(const ValueKey('pl-pl-empty')),
      matching: find.byTooltip(tr('Playlist actions')),
    );
    await tester.ensureVisible(pop);
    await tester.pumpAndSettle();
    await tester.tap(pop);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    if (dir != null) {
      await savePng(tester, key, p.join(dir, 'playlist_editor_empty.png'));
    }
  }, skip: dir == null);

  testWidgets('screenshot playlist editor at 280 with long names', (
    tester,
  ) async {
    // A phone: no keyboard hint, which is what a 280 px screen really shows.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(280, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = twoPlaylists();
    lib.createPlaylist(
      'A very long playlist name that has to truncate somewhere sensible',
      paths: [
        '/demo/blue_hour.mp3',
        '/demo/amber.flac',
        '/demo/night_drive.mp3',
        '/demo/untagged.ogg',
      ],
      id: 'pl-long',
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
          ),
        ),
      ),
    );
    await tester.pump();
    await openSheet(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    final pop = find.descendant(
      of: find.byKey(const ValueKey('pl-pl-long')),
      matching: find.byTooltip(tr('Playlist actions')),
    );
    await tester.ensureVisible(pop);
    await tester.pumpAndSettle();
    await tester.tap(pop);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    if (dir != null) {
      await savePng(tester, key, p.join(dir, 'playlist_editor_280.png'));
    }
  }, skip: dir == null);

  testWidgets('screenshot playlist track editor in Arabic at 320', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: twoPlaylists(),
          ),
        ),
      ),
    );
    await tester.pump();
    await openSheet(tester);
    if (find.byTooltip(tr('Playlist actions')).evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -320));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tracks')));
    await tester.pumpAndSettle();
    if (dir != null) {
      await savePng(tester, key, p.join(dir, 'playlist_editor_320_ar.png'));
    }
  }, skip: dir == null);

  testWidgets('edit tracks: remove, undo, and drag to reorder', (tester) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    // One in the queue behind the sheet, one in the editor.
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNWidgets(2));

    final morning = lib.playlistById('pl-a')!;
    expect(morning.paths, ['/demo/blue_hour.mp3', '/demo/amber.flac']);

    // Remove the first track, then put it back.
    await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
    await tester.pumpAndSettle();
    expect(morning.paths, ['/demo/amber.flac']);
    await tester.tap(find.byKey(const ValueKey('edit-undo')));
    await tester.pumpAndSettle();
    expect(morning.paths, ['/demo/blue_hour.mp3', '/demo/amber.flac']);

    // Drag the second row above the first.
    final first = tester.getCenter(find.byIcon(Icons.drag_handle).first);
    final second = tester.getCenter(find.byIcon(Icons.drag_handle).last);
    final g = await tester.startGesture(second);
    await tester.pump(const Duration(milliseconds: 100));
    final dy = (second.dy - first.dy) / 8;
    for (var i = 0; i < 9; i++) {
      await g.moveBy(Offset(0, -dy));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(morning.paths, ['/demo/amber.flac', '/demo/blue_hour.mp3']);
  });

  // Reordering at a large text setting: the rows are twice as tall, so the drag
  // has twice the distance to travel, and the handle a thumb grabs is the same
  // size. What matters is not that the gesture feels right but that the order
  // changes and nothing is lost on the way - a drag that drops a row would be a
  // playlist quietly shorter than it was.
  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('a drag reorders at 2x on ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} in ${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      // The rest of this file expects English, so the language goes back with the
      // size and the scaler - leaving it set failed the seven tests after these.
      addTearDown(() => GxL10n.lang = GxLang.en);
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // Six tracks, so the last row is well below the first and the drag has real
      // distance to cover.
      final lib = GxLibrary();
      final paths = <String>[];
      for (var i = 0; i < 6; i++) {
        final path = '/m/six/$i.mp3';
        paths.add(path);
        lib.entries[path] = GxEntry(path, 'Track $i')..durationMs = 1000;
      }
      lib.createPlaylist('Six', paths: paths, id: 'p1');
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          initialLibrary: lib,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('playlist-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr('Playlist actions')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Edit tracks')));
      await tester.pumpAndSettle();

      final playlist = lib.playlistById('p1')!;
      final before = List<String>.from(playlist.paths);
      final handles = find.byIcon(Icons.drag_handle);
      final first = tester.getCenter(handles.first);
      final second = tester.getCenter(handles.at(1));
      final g = await tester.startGesture(second);
      await tester.pump(const Duration(milliseconds: 100));
      final dy = (second.dy - first.dy) / 8;
      for (var i = 0; i < 10; i++) {
        await g.moveBy(Offset(0, -dy));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await g.up();
      await tester.pumpAndSettle();

      final after = playlist.paths;
      // ignore: avoid_print
      print('reorder ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: ${before.join(",")} -> ${after.join(",")}');
      expect(after.length, before.length,
          reason: 'the drag lost or duplicated a track: ${after.length} rows '
              'for ${before.length}');
      expect(after.toSet(), before.toSet(),
          reason: 'the drag changed which tracks are in the playlist');
      expect(after.first, before[1],
          reason: 'the second row was dragged to the top and is not there: '
              '${after.join(",")}');
      expect(tester.takeException(), isNull,
          reason: 'reordering overflowed at ${c.$2}x');
    });
  }

  setUpAll(() => loadTestFonts(arabic: true));

  testWidgets('chip opens the sheet; tapping a playlist loads and names it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Queue'), findsOneWidget);

    await openSheet(tester);
    expect(find.text('Morning'), findsOneWidget);
    expect(find.text('Night'), findsOneWidget);

    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();

    // Morning has two tracks: the queue is now just those two.
    expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsNothing);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
    expect(find.text('Morning'), findsOneWidget); // the chip
    expect(find.text('2 tracks  ·  7:53'), findsOneWidget);
  });

  testWidgets('editing the queue marks it modified and save writes it back', (
    tester,
  ) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('queue-save')), findsNothing);

    // Remove the first track from the queue.
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('queue-save')), findsOneWidget);
    expect(lib.playlistById('pl-a')!.paths.length, 2); // not saved yet

    await tester.tap(find.byKey(const ValueKey('queue-save')));
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-a')!.paths, ['/demo/amber.flac']);
    expect(find.byKey(const ValueKey('queue-save')), findsNothing);
  });

  testWidgets('switching away with unsaved edits asks before dropping them', (
    tester,
  ) async {
    await pump(tester);
    await openSheet(tester);
    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    await openSheet(tester);
    await tester.tap(find.text('Night'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsOneWidget);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNothing);
  });

  testWidgets('a smart list plays from the sheet and belongs to no playlist', (
    tester,
  ) async {
    final lib = await pump(tester);
    lib.played('/demo/amber.flac');
    lib.toggleFavorite('/demo/blue_hour.mp3');
    await openSheet(tester);
    // The smart lists are one row of chips now, each labelled with its count.
    expect(find.textContaining('Most played'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('smart-mostPlayed')));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsNothing);
    expect(find.text('Queue'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-save')), findsNothing);
  });

  testWidgets('a playlist whose files are gone is flagged and can be cleaned', (
    tester,
  ) async {
    final lib = await pump(tester);
    // The index is the only thing that knows a file is gone: a scan marks the
    // entry and the playlist reads the mark, so the fixture marks the two rows
    // that are gone on this machine rather than hoping a stat notices.
    // Both playlists name files that are gone on this machine, which is what
    // the two flags on the two rows are about; Morning has two of them.
    for (final path in [
      '/demo/blue_hour.mp3',
      '/demo/amber.flac',
      '/demo/night_drive.mp3',
    ]) {
      lib.entries[path]!.missing = true;
    }
    await tester.pump();
    await openSheet(tester);
    expect(find.byIcon(Icons.error_outline), findsNWidgets(2));

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('pl-pl-a')),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove missing (2)'));
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-a')!.paths, isEmpty);
  });

  testWidgets('a duplicate playlist name is refused in the dialog itself', (
    tester,
  ) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('new-from-queue')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'morning');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('That name is already used'), findsOneWidget);
    expect(lib.playlists.length, 2);
    // Fixing the name lets it through.
    await tester.enterText(find.byType(TextField), 'Morning two');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(lib.playlists.length, 3);
  });

  testWidgets('deleting a playlist can be undone', (tester) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('pl-pl-b')),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-b'), isNull);
    expect(find.text('Deleted "Night"'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(lib.playlistById('pl-b'), isNotNull);
    expect(lib.playlistById('pl-b')!.paths, ['/demo/night_drive.mp3']);
  });

  testWidgets('new playlist from the queue appears in the sheet', (
    tester,
  ) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(const ValueKey('new-from-queue')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Road trip');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(lib.playlistNamed('Road trip'), isNotNull);
    expect(lib.playlistNamed('Road trip')!.paths.length, 4);
    expect(find.text('Road trip'), findsWidgets);
  });

  testWidgets('reorder undo reconciles with changes made since the drag', (
    tester,
  ) async {
    final lib = await pump(tester);
    lib.setPlaylistTracks('pl-a', const [
      '/demo/blue_hour.mp3',
      '/demo/amber.flac',
      '/demo/night_drive.mp3',
    ]);
    final morning = lib.playlistById('pl-a')!;
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();

    // Drag the last row to the top: blue, amber, night becomes night, blue, amber.
    final handles = find.byIcon(Icons.drag_handle);
    final last = tester.getCenter(handles.last);
    final first = tester.getCenter(handles.first);
    final g = await tester.startGesture(last);
    await tester.pump(const Duration(milliseconds: 100));
    final dy = (last.dy - first.dy) / 10;
    for (var i = 0; i < 11; i++) {
      await g.moveBy(Offset(0, -dy));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(morning.paths, [
      '/demo/night_drive.mp3',
      '/demo/blue_hour.mp3',
      '/demo/amber.flac',
    ]);

    // Closing ends the session and offers the undo.
    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();

    // Something else removes a track between the drag and the Undo, so the
    // snapshot and the playlist no longer describe the same set of tracks.
    lib.setPlaylistTracks('pl-a', const [
      '/demo/night_drive.mp3',
      '/demo/amber.flac',
    ]);
    expect(morning.paths, ['/demo/night_drive.mp3', '/demo/amber.flac']);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    // The deleted track stays deleted; the rest go back to their old order.
    expect(morning.paths, ['/demo/amber.flac', '/demo/night_drive.mp3']);
  });

  testWidgets('the playlist editor can open the tag editor for a track', (
    tester,
  ) async {
    final lib = await pump(tester);
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-tags-0')));
    await tester.pumpAndSettle();
    // The dialog is up, over the page rather than over the sheet - and its title
    // names the track it will write to.
    expect(find.byKey(const ValueKey('tag-dialog-title')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('tag-title')),
      'Edited from the playlist',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();
    expect(
      GxTagOverrides.instance.of('/demo/blue_hour.mp3')!.title,
      'Edited from the playlist',
    );
    expect(
      lib.entries['/demo/blue_hour.mp3']!.title,
      'Edited from the playlist',
    );
  });

  testWidgets(
    'the playlist editor can be filtered, and a drag does nothing then',
    (tester) async {
      final lib = await pump(tester);
      lib.setPlaylistTracks('pl-a', const [
        '/demo/blue_hour.mp3',
        '/demo/amber.flac',
        '/demo/night_drive.mp3',
      ]);
      final morning = lib.playlistById('pl-a')!;
      await openSheet(tester);
      await tester.tap(find.byTooltip(tr('Playlist actions')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit tracks'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit-search')),
        'amber',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('amber'), findsWidgets);
      expect(find.textContaining('blue_hour'), findsNothing);
      // Dragging while filtered would move rows nobody can see.
      final handle = find.byIcon(Icons.drag_handle);
      final g = await tester.startGesture(tester.getCenter(handle.first));
      await tester.pump(const Duration(milliseconds: 100));
      await g.moveBy(const Offset(0, -120));
      await tester.pump(const Duration(milliseconds: 100));
      await g.up();
      await tester.pumpAndSettle();
      expect(morning.paths, [
        '/demo/blue_hour.mp3',
        '/demo/amber.flac',
        '/demo/night_drive.mp3',
      ]);
    },
  );

  testWidgets('bulk actions stay on screen but off while a filter hides rows', (
    tester,
  ) async {
    final lib = await pump(tester);
    lib.setPlaylistTracks('pl-a', const [
      '/demo/blue_hour.mp3',
      '/demo/amber.flac',
      '/demo/amber.flac',
      '/demo/gone.mp3',
    ]);
    final morning = lib.playlistById('pl-a')!;
    await openSheet(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();

    TextButton bulk(String label) => tester.widget<TextButton>(
      find
          .ancestor(
            of: find.textContaining(label),
            matching: find.byType(TextButton),
          )
          .first,
    );

    // Unfiltered, both bulk actions are live and their counts are the whole
    // playlist.
    expect(bulk('Remove duplicates').onPressed, isNotNull);
    expect(bulk('Remove missing').onPressed, isNotNull);
    expect(
      find.textContaining('Not available while a filter is active'),
      findsNothing,
    );

    await tester.enterText(find.byKey(const ValueKey('edit-search')), 'amber');
    await tester.pumpAndSettle();

    // Filtered, both stay on screen - a control that vanishes reads as a bug -
    // but they are off, because each one reaches rows the filter is hiding,
    // and a line under them says why.
    expect(bulk('Remove duplicates').onPressed, isNull);
    expect(bulk('Remove missing').onPressed, isNull);
    expect(
      find.textContaining('Not available while a filter is active'),
      findsOneWidget,
    );

    // Tapping a disabled action changes nothing: the duplicate and the
    // missing file are both still in the playlist.
    await tester.tap(
      find.textContaining('Remove duplicates'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(morning.paths.length, 4);
    expect(morning.paths.where((x) => x.endsWith('amber.flac')).length, 2);
    expect(morning.paths.contains('/demo/gone.mp3'), isTrue);
  });
}
