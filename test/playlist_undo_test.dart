import 'dart:io';

import 'package:material_ui/material_ui.dart';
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
  // The keyboard is global to the file: a test that fails with a key
  // held down would otherwise press it for every test after it.
  setUp(resetInputState);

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
    // Exactly one toast: the hand-off is idempotent, so a second caller must
    // find nothing left to show rather than posting a duplicate.
    expect(find.byType(SnackBar), findsOneWidget);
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
  testWidgets('the undo toast clears the gesture bar', (tester) async {
    final lib = libWithPlaylist();
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    await openEditor(tester, lib);
    await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(210, 40));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(SnackBar));
    final action = tester.getRect(find.text(tr('Undo')));
    final gestureLine = 820 - 34;
    // A tap on the action must not land in the system gesture strip.
    expect(action.bottom, lessThanOrEqualTo(gestureLine.toDouble()));
    // The bar itself used to reach to the bottom of the window with its
    // padding carrying the content clear of the strip. The transport is the
    // Scaffold's bottom bar now, so the toast is laid out above it and the
    // whole toast - not only its content - clears the strip.
    expect(bar.bottom, lessThanOrEqualTo(gestureLine.toDouble()));
  });

  testWidgets('a two-digit count fits the toast at 320 wide', (tester) async {
    final lib = GxLibrary();
    final paths = <String>[];
    for (var i = 0; i < 13; i++) {
      final path = '/m/album/$i.mp3';
      paths.add(path);
      lib.entries[path] = GxEntry(path, 'Track $i')..durationMs = 1000;
    }
    lib.createPlaylist('Long one', paths: paths, id: 'p1');
    await openEditor(tester, lib);
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
      await tester.pumpAndSettle();
    }
    // The toast is what we are measuring, so shrink to a phone before showing
    // it: the editor itself needs the taller screen to list 13 rows.
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 30));
    await tester.pumpAndSettle();

    final label = find.text('12 tracks removed');
    expect(label, findsOneWidget);
    final text = tester.getRect(label);
    final action = tester.getRect(find.text(tr('Undo')));
    // One line each, in reading order, and both inside the screen.
    expect(text.height, lessThan(24));
    expect(text.right, lessThanOrEqualTo(action.left));
    expect(action.right, lessThanOrEqualTo(320));
  });
  testWidgets('the two-digit toast fits at 320 wide in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    final lib = GxLibrary();
    final paths = <String>[];
    for (var i = 0; i < 13; i++) {
      final path = '/m/album/$i.mp3';
      paths.add(path);
      lib.entries[path] = GxEntry(path, 'Track $i')..durationMs = 1000;
    }
    lib.createPlaylist('Long one', paths: paths, id: 'p1');
    await openEditor(tester, lib);
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byTooltip(tr('Remove from playlist')).first);
      await tester.pumpAndSettle();
    }
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Close')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(160, 30));
    await tester.pumpAndSettle();

    final label = find.text(trRemoved(12));
    expect(label, findsOneWidget);
    final text = tester.getRect(label);
    final action = tester.getRect(find.text(tr('Undo')));
    // Mirrored: the action sits at the leading edge, which is the left in RTL,
    // and neither piece is clipped.
    expect(action.left, lessThan(text.left));
    expect(action.left, greaterThanOrEqualTo(0));
    expect(text.right, lessThanOrEqualTo(320));
    // Two lines, not one. With real Arabic glyphs the label and "تراجع" do not
    // fit one 320 px line: it measures 30 px tall, where this assertion used to
    // demand under 24 and passed only because the harness drew boxes instead of
    // letters. What matters is that the toast grew to hold its text rather than
    // clipping it, so the ceiling is two lines.
    expect(
      text.height,
      lessThan(48),
      reason: 'the toast grew past two lines at 320 px in Arabic',
    );
  });
}
