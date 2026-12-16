import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

GxLibrary libWithPlaylist() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  l.createPlaylist(
    'قائمة الليل',
    paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  l.createPlaylist(
    'قائمة مفقودة',
    paths: const ['/gone/one.mp3', '/gone/two.mp3'],
    id: 'pl-gone',
  );
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  Future<GlobalKey> pumpPlayer(WidgetTester tester) async {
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
            initialLibrary: libWithPlaylist(),
          ),
        ),
      ),
    );
    await tester.pump();
    return key;
  }

  testWidgets('dialogs: new playlist', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-from-queue')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'dialog_new_playlist_ar.png'));
  }, skip: dir == null);

  testWidgets('dialogs: delete a playlist', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Delete')).last);
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'dialog_delete_playlist_ar.png'));
  }, skip: dir == null);

  testWidgets('dialogs: remove a track from the queue', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byTooltip(tr('Track actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Remove')).last);
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'dialog_remove_track_ar.png'));
  }, skip: dir == null);

  testWidgets('dialogs: a playlist whose tracks are all missing', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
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
            library: libWithPlaylist(),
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
    await tester.ensureVisible(find.text(tr('Playlists')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Playlists')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قائمة مفقودة'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'dialog_all_missing_ar.png'));
  }, skip: dir == null);
}
