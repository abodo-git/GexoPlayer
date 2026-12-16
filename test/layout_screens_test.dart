import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


GxLibrary lib() {
  final l = GxLibrary();
  void add(String p, String t, String a, String al, int n) =>
      l.entries[p] = GxEntry(
        p,
        t,
        artist: a,
        album: al,
        trackNumber: n,
        durationMs: 200000,
        genre: 'Pop',
      );
  add(
    '/m/a/1.mp3',
    'A very long song title that keeps going and going',
    'Gexo Quartet with Friends',
    'Tone Poems Deluxe Edition',
    1,
  );
  add(
    '/m/a/2.mp3',
    'Amber',
    'Gexo Quartet with Friends',
    'Tone Poems Deluxe Edition',
    2,
  );
  add('/m/b/1.mp3', 'أغنية طويلة جدا باللغة العربية', 'فنان', 'ألبوم', 1);
  l.favorites.add('/m/a/2.mp3');
  l.played('/m/b/1.mp3');
  l.savePlaylist('Night shift with a long name', ['/m/b/1.mp3']);
  return l;
}

/// Many playlists, long names, duplicates and paths that are not on disk.
GxLibrary playlistHeavyLib() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  l.createPlaylist('Morning drive', paths: ['/demo/blue_hour.mp3'], id: 'p1');
  l.createPlaylist(
    'Night shift with a very long name that keeps going',
    paths: ['/demo/amber.flac', '/demo/amber.flac', '/missing/gone.mp3'],
    id: 'p2',
  );
  l.createPlaylist(
    'قائمة عربية باسم طويل جدا للاختبار',
    paths: ['/demo/night_drive.mp3'],
    id: 'p3',
  );
  for (var i = 4; i <= 9; i++) {
    l.createPlaylist('Playlist $i', paths: ['/demo/blue_hour.mp3'], id: 'p$i');
  }
  return l;
}

const lrc =
    '[00:00.00]Streetlights hum along the shore and the very long line wraps\n[00:05.00]Waves\n';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  final sizes = {
    '280x700': const Size(280, 700),
    '320x568': const Size(320, 568),
    '360x640': const Size(360, 640),
    '1280x720': const Size(1280, 720),
    '1000x700': const Size(1000, 700),
    '999x700': const Size(999, 700),
  };

  Widget host(Size size, double scale, Widget home) => MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(debugShowCheckedModeBanner: false, home: home),
  );

  for (final e in sizes.entries) {
    for (final scale in [1.0, 1.6]) {
      for (final ar in [false, true]) {
        final tag = '${e.key} x$scale ${ar ? 'ar' : 'en'}';

        testWidgets('library $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              LibraryPage(
                library: lib(),
                palette: modernPalette,
                coverLoader: (p) async => cover,
                onChanged: () {},
                onPlay: (t, s) async {},
                onAdd: (t) async {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final tab in [
            GxL10n.lang == GxLang.ar ? 'ألبومات' : 'Albums',
            tr('Artists'),
            tr('Genres'),
            tr('Folders'),
            tr('Favorites'),
            tr('Recent'),
            tr('Playlists'),
          ]) {
            await tester.tap(find.text(tab), warnIfMissed: false);
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('playlist track editor $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              PlayerPage(
                backend: FakeBackend(),
                persist: false,
                initialTracks: demoTracks(cover: cover),
                initialLibrary: playlistHeavyLib(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('playlist-chip')));
          await tester.pumpAndSettle();
          // At the smallest heights the playlist rows start below the fold.
          if (find.byTooltip(tr('Playlist actions')).evaluate().isEmpty) {
            await tester.drag(
              find.byType(ListView).last,
              const Offset(0, -320),
            );
            await tester.pumpAndSettle();
          }
          final pop = find.byTooltip(tr('Playlist actions')).first;
          await tester.ensureVisible(pop);
          await tester.pumpAndSettle();
          await tester.tap(pop);
          await tester.pumpAndSettle();
          final editItem = find.text(tr('Edit tracks'));
          await tester.ensureVisible(editItem);
          await tester.pumpAndSettle();
          await tester.tap(editItem);
          await tester.pumpAndSettle();
          // The editor is open when its own controls are on screen.
          expect(find.byTooltip(tr('Close')), findsOneWidget);
          expect(find.byTooltip(tr('Remove from playlist')), findsWidgets);
          expect(find.byIcon(Icons.drag_handle), findsWidgets);
          expect(tester.takeException(), isNull);
        });

        testWidgets('library selection $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              LibraryPage(
                library: lib(),
                palette: modernPalette,
                coverLoader: (p) async => cover,
                onChanged: () {},
                onPlay: (t, s) async {},
                onAdd: (t) async {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Tone Poems Deluxe Edition'));
          await tester.pumpAndSettle();
          await tester.longPress(find.text('Amber'));
          await tester.pump();
          expect(find.textContaining(tr('Selected')), findsOneWidget);
          expect(find.text(tr('Done')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('queue selection $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              PlayerPage(
                backend: FakeBackend(),
                persist: false,
                initialTracks: demoTracks(cover: cover),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.longPress(find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')));
          await tester.pump();
          // The bar has to render at this size; which rows are on screen
          // varies, so only its presence is asserted here.
          expect(find.textContaining(tr('Selected')), findsOneWidget);
          expect(find.text(tr('Remove')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('queue row menu $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              PlayerPage(
                backend: FakeBackend(),
                persist: false,
                initialTracks: demoTracks(cover: cover),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.more_horiz).first);
          await tester.pumpAndSettle();
          expect(find.text(tr('Move to bottom')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('playlist sheet $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              PlayerPage(
                backend: FakeBackend(),
                persist: false,
                initialTracks: demoTracks(cover: cover),
                initialLibrary: playlistHeavyLib(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('playlist-chip')));
          await tester.pumpAndSettle();
          // The sheet really opened, not just a missed tap.
          expect(find.text(tr('Playlists')), findsWidgets);
          expect(
            find.byKey(const ValueKey('smart-favorites')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        });

        testWidgets('now playing $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          final tick = ValueNotifier(0);
          final engine = AudioEngine(
            backend: FakeBackend(),
            onChanged: () => tick.value++,
            checkFiles: false,
          );
          engine.playlist.add(demoTracks(cover: cover));
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              NowPlayingPage(
                engine: engine,
                changes: tick,
                position: ValueNotifier(Duration.zero),
                duration: ValueNotifier(const Duration(minutes: 3)),
                palette: modernPalette,
                lyricsLoader: (_) async => GxLyrics.parse(lrc),
              ),
            ),
          );
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testWidgets('equalizer sheet $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          final engine = AudioEngine(
            backend: FakeBackend(),
            onChanged: () {},
            checkFiles: false,
          );
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              Builder(
                builder: (c) => TextButton(
                  onPressed: () => GxEqSheet.show(
                    c,
                    engine: engine,
                    palette: modernPalette,
                    onChanged: () {},
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testWidgets('appearance + settings sheets $tag', (tester) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            host(
              e.value,
              scale,
              PlayerPage(
                backend: FakeBackend(),
                persist: false,
                initialTracks: demoTracks(cover: cover),
              ),
            ),
          );
          await tester.pumpAndSettle();
          // Narrow windows keep appearance in the overflow menu; wide ones
          // have the palette button in the header.
          if (find.byIcon(Icons.palette).evaluate().isNotEmpty) {
            await tester.tap(find.byIcon(Icons.palette));
          } else {
            await tester.tap(find.byIcon(Icons.more_vert));
            await tester.pumpAndSettle();
            await tester.tap(find.text(tr('Appearance')));
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tapAt(const Offset(2, 2));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.more_vert));
          await tester.pumpAndSettle();
          await tester.tap(find.text(tr('Settings')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
