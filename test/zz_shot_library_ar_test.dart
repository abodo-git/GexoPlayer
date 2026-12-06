import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

GxLibrary lib() {
  final l = GxLibrary();
  final cover = File('test/fixtures/cover.png').readAsBytesSync();
  for (final t in demoTracks(cover: cover)) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..genre = t.album == 'Tone Poems' ? 'Jazz' : 'Electronic'
      ..durationMs = t.duration?.inMilliseconds;
  }
  l.favorites.add('/demo/blue_hour.mp3');
  l.createPlaylist(
    'قائمة الصباح',
    paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  Future<GlobalKey> pump(WidgetTester tester) async {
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
            library: lib(),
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
    return key;
  }

  testWidgets('library in Arabic: albums', (tester) async {
    final key = await pump(tester);
    await savePng(tester, key, '$dir/library_albums_ar.png');
  }, skip: dir == null);

  testWidgets('library in Arabic: playlists', (tester) async {
    final key = await pump(tester);
    await tester.ensureVisible(find.text(tr('Playlists')));
    await tester.tap(find.text(tr('Playlists')));
    await tester.pumpAndSettle();
    await savePng(tester, key, '$dir/library_playlists_ar.png');
  }, skip: dir == null);

  testWidgets('library in Arabic: artists', (tester) async {
    final key = await pump(tester);
    await tester.ensureVisible(find.text(tr('Artists')));
    await tester.tap(find.text(tr('Artists')));
    await tester.pumpAndSettle();
    await savePng(tester, key, '$dir/library_artists_ar.png');
  }, skip: dir == null);

  testWidgets('library in Arabic: search', (tester) async {
    final key = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'أحمد');
    await tester.pumpAndSettle();
    await savePng(tester, key, '$dir/library_search_ar.png');
  }, skip: dir == null);
}
