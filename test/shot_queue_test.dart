import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

Future<GlobalKey> pump(
  WidgetTester tester,
  Size size, {
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: demoLibrary(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return key;
}

GxLibrary demoLibrary() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  l.createPlaylist(
    'Morning drive',
    paths: ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  l.createPlaylist(
    'Night shift with a long name',
    paths: ['/demo/night_drive.mp3'],
    id: 'pl-b',
  );
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  testWidgets('first run offers both queue and library entry points', (
    tester,
  ) async {
    stubPathProvider();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
          home: PlayerPage(backend: FakeBackend(), persist: true),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('empty-add-files')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-scan-folder')), findsOneWidget);
    expect(find.text('Scan a folder'), findsOneWidget);
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_empty_first_run.png'));
    }
  });

  testWidgets('empty queue offers adding files', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
          home: PlayerPage(backend: FakeBackend(), persist: false),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('empty-add-files')), findsOneWidget);
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_empty.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('selection mode at 420 wide', (tester) async {
    final key = await pump(tester, const Size(420, 820));
    // By key: at 320 wide the row draws the title alone (the artist steps
    // aside below 360), so the name is not an identity.
    await tester.longPress(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')),
    );
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_select_420.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('selection mode at 320 wide', (tester) async {
    final key = await pump(tester, const Size(320, 640));
    // By key: at 320 wide the row draws the title alone (the artist steps
    // aside below 360), so the name is not an identity.
    await tester.longPress(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')),
    );
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_select_320.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('playlist sheet at 420 wide', (tester) async {
    final key = await pump(tester, const Size(420, 820));
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'playlist_sheet_420.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('selection mode at 320 wide in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    final key = await pump(tester, const Size(320, 640));
    // By key: at 320 wide the row draws the title alone (the artist steps
    // aside below 360), so the name is not an identity.
    await tester.longPress(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')),
    );
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_select_320_ar.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('playlist sheet with unsaved changes', (tester) async {
    final key = await pump(tester, const Size(420, 820));
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Morning drive'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'playlist_sheet_dirty_420.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('header at 320 and 420 wide', (tester) async {
    for (final w in [320.0, 420.0]) {
      final key = await pump(tester, Size(w, 700));
      if (dir.isNotEmpty) {
        await savePng(tester, key, p.join(dir, 'header_${w.toInt()}.png'));
      }
    }
  }, skip: dir.isEmpty);

  testWidgets('shortcut sheet at 320 wide', (tester) async {
    final key = await pump(tester, const Size(320, 640));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keyboard shortcuts'));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'shortcuts_320.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('playlist sheet at 280 wide, text x1.6, Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    final key = await pump(tester, const Size(280, 700), scale: 1.6);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'playlist_sheet_280_ar16.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('now playing with playlist actions', (tester) async {
    final key = await pump(tester, const Size(420, 820));
    await tester.tap(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'now_playing_420.png'));
    }
  }, skip: dir.isEmpty);

  testWidgets('row menu open at 1000 wide', (tester) async {
    final key = await pump(tester, const Size(1000, 700));
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_menu_1000.png'));
    }
  }, skip: dir.isEmpty);
}
