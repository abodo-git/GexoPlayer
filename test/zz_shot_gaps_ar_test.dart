import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/playlist_picker.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Screens that had no Arabic frame on record: the shortcuts sheet, a rename
/// dialog, the empty queue, the equalizer and the add-to-playlist picker.
GxLibrary libWith(int playlists) {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  for (var i = 0; i < playlists; i++) {
    l.createPlaylist(
      i == 0 ? 'الصباح' : 'قائمة $i',
      paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
      id: 'pl-$i',
    );
  }
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  Future<GlobalKey> pumpPlayer(
    WidgetTester tester, {
    bool empty = false,
  }) async {
    tester.view.physicalSize = Size(420 * shotDpr, 820 * shotDpr);
    tester.view.devicePixelRatio = shotDpr;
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
            initialTracks: empty ? const [] : demoTracks(),
            initialLibrary: libWith(2),
          ),
        ),
      ),
    );
    await tester.pump();
    return key;
  }

  // "Save playlist" was in this list and is not a route from this menu any
  // more: the menu offers settings, shortcuts, the library, adding files and
  // sorting, and the save dialog opens from the playlist chip. The audit now
  // walks a route that exists.
  for (final label in ['Settings', 'Appearance', 'Open the library']) {
    testWidgets('route audit: $label', (tester) async {
      GxL10n.lang = GxLang.ar;
      final key = await pumpPlayer(tester);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr(label)));
      await tester.pumpAndSettle();
      await savePng(
        tester,
        key,
        p.join(dir!, 'audit_${label.replaceAll(' ', '_')}_ar.png'),
      );
    }, skip: dir == null);
  }

  testWidgets('route audit: appearance with a colour accent chosen', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Appearance')));
    await tester.pumpAndSettle();
    // The ring on the default swatch and the check on a chosen colour are two
    // different marks; a frame of the default only proves the ring.
    await tester.tap(find.byKey(ValueKey('accent-${accentChoices[1]}')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'audit_Appearance_accent_ar.png'));
  }, skip: dir == null);

  testWidgets('route audit: unsaved changes', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الصباح'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قائمة 1'));
    await tester.pumpAndSettle();
    expect(find.text(tr('Unsaved changes')), findsOneWidget);
    await savePng(tester, key, p.join(dir!, 'audit_unsaved_ar.png'));
  }, skip: dir == null);

  testWidgets('gaps: keyboard shortcuts', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Keyboard shortcuts')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'gaps_shortcuts_ar.png'));
  }, skip: dir == null);

  testWidgets('gaps: rename dialog', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    // Rename lives in the row's own menu, not on the row.
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Rename')).last);
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'gaps_rename_ar.png'));
  }, skip: dir == null);

  testWidgets('gaps: empty queue', (tester) async {
    GxL10n.lang = GxLang.ar;
    final key = await pumpPlayer(tester, empty: true);
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'gaps_empty_ar.png'));
  }, skip: dir == null);

  testWidgets('gaps: equalizer', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = Size(420 * shotDpr, 820 * shotDpr);
    tester.view.devicePixelRatio = shotDpr;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (c) => Scaffold(
              backgroundColor: modernPalette.windowBg,
              body: Center(
                child: TextButton(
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
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'gaps_eq_ar.png'));
  }, skip: dir == null);

  testWidgets('gaps: add to playlist picker', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = Size(420 * shotDpr, 820 * shotDpr);
    tester.view.devicePixelRatio = shotDpr;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = libWith(14);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (c) => Scaffold(
              backgroundColor: modernPalette.windowBg,
              body: Center(
                child: TextButton(
                  onPressed: () => GxPlaylistPicker.show(
                    c,
                    library: lib,
                    paths: const ['/demo/amber.flac'],
                    palette: modernPalette,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'gaps_picker_ar.png'));
  }, skip: dir == null);
}
