import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A playlist that has become empty (every track removed, or a fresh one) is a
/// state with an action, not a count of nothing.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  GxLibrary libWithEmptyPlaylist() {
    final l = GxLibrary();
    for (final t in demoTracks()) {
      l.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 1000;
    }
    l.createPlaylist('Night shift', paths: const [], id: 'p1');
    l.createPlaylist('Morning', paths: [demoTracks()[0].path], id: 'p2');
    return l;
  }

  Future<void> pumpPlayer(
    WidgetTester tester,
    GxLibrary lib, {
    GlobalKey? key,
  }) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final page = PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: const [],
      initialLibrary: lib,
    );
    final app = MaterialApp(debugShowCheckedModeBanner: false, home: page);
    // The boundary wraps the whole app, not the page: a sheet is a route above
    // the page and would be outside a boundary placed inside it.
    await tester.pumpWidget(
      key == null ? app : RepaintBoundary(key: key, child: app),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an empty playlist is labelled as empty, not as 0 tracks', (
    tester,
  ) async {
    final lib = libWithEmptyPlaylist();
    final key = GlobalKey();
    await pumpPlayer(tester, lib, key: key);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    expect(find.text(tr('Empty playlist')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pl-p1')),
        matching: find.text('0 tracks'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pl-p2')),
        matching: find.textContaining('1 track'),
      ),
      findsOneWidget,
    );
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'playlist_empty_row.png'));
    }
  });

  testWidgets('opening an empty playlist says so in the queue', (tester) async {
    final lib = libWithEmptyPlaylist();
    final key = GlobalKey();
    await pumpPlayer(tester, lib, key: key);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night shift'));
    await tester.pumpAndSettle();
    expect(find.text(tr('This playlist is empty.')), findsOneWidget);
    expect(find.text(tr('Nothing queued yet.')), findsNothing);
    // The action on screen is the one that fills it.
    expect(find.byKey(const ValueKey('empty-add-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-add-files')), findsNothing);
    if (dir.isNotEmpty) {
      await savePng(tester, key, p.join(dir, 'queue_empty_playlist.png'));
    }
  });
}
