import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Removing tracks from a playlist writes through, so the sheet can close
/// safely - but the undo history used to close with it. One toast on the
/// player restores the whole session's removals.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  GxLibrary libWithPlaylist() {
    final l = GxLibrary();
    for (final t in demoTracks()) {
      l.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 1000;
    }
    l.createPlaylist(
      'Night shift',
      paths: demoTracks().map((t) => t.path).toList(),
      id: 'p1',
    );
    return l;
  }

  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  Future<void> openEditor(
    WidgetTester tester,
    GxLibrary lib, {
    GlobalKey? shotKey,
  }) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final page = PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: demoTracks(cover: cover),
      initialLibrary: lib,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: shotKey == null
            ? page
            : RepaintBoundary(key: shotKey, child: page),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Playlist actions')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tracks')));
    await tester.pumpAndSettle();
  }

  testWidgets('closing the editor offers one undo for the whole batch', (
    tester,
  ) async {
    final lib = libWithPlaylist();
    final before = lib.playlistById('p1')!.paths.length;
    final key = GlobalKey();
    await openEditor(tester, lib, shotKey: key);

    // Remove two tracks, then leave the editor and the sheet.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
      await tester.pumpAndSettle();
    }
    expect(lib.playlistById('p1')!.paths.length, before - 2);

    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();
    // The playlists sheet is still open here; closing it reveals the toast.
    await tester.tapAt(const Offset(210, 40));
    await tester.pumpAndSettle();

    expect(find.textContaining('2 tracks removed'), findsOneWidget);
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/undo_toast.png');
    }
    // The action label defaulted to black on this surface (1.25:1), which is
    // invisible: it has to be a tone that reads on the snackbar.
    final label = tester.renderObject<RenderParagraph>(find.text(tr('Undo')));
    final colour = label.text.style!.color!;
    final bar = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      contrastRatio(colour, bar.color!),
      greaterThanOrEqualTo(4.5),
      reason: 'undo action label is not readable on the snackbar',
    );
    await tester.tap(find.text(tr('Undo')));
    await tester.pumpAndSettle();
    expect(lib.playlistById('p1')!.paths.length, before);
  });

  testWidgets('closing the editor without removals shows no undo', (
    tester,
  ) async {
    final lib = libWithPlaylist();
    await openEditor(tester, lib);
    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(210, 40));
    await tester.pumpAndSettle();
    expect(find.text(tr('Undo')), findsNothing);
  });
}
