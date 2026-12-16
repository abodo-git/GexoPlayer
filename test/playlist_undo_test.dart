import 'dart:io';

import 'package:path/path.dart' as p;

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
///
/// At a large text setting the toast is the only way back to a removal, so what
/// matters is not its height but that the Undo action is on screen and that
/// pressing it puts the tracks back. Measured at 2x: 420x820 gives a label 258x33
/// and an action 66x40, in Arabic 265x59 and 59x40; at 360x480 the label wraps to
/// three lines, 198x66, and the action is still inside the window at 246..312. The
/// undo restores all thirteen tracks in every case.
///
/// Measured and not asserted: the action is 40 tall at 2x. That is Material's own
/// SnackBarAction height rather than a box this app sets, and whether a snackbar's
/// action has to be 44 is a decision about snackbars, not something to slip in
/// here.
///
/// Plant, and it fired in the shape that matters: an eight-word action label. The
/// label grows to 388 wide, the action is not drawn at all (0x0) and the case fails
/// with "the undo action is not in the toast" - so when the toast runs out of room
/// the action disappears rather than shrinking, and that is what this holds
/// against.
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
      await savePng(tester, key, p.join(dir, 'undo_toast.png'));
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
  // The toast at a large text setting, where it is the only way back to a
  // removal. The threshold is not its height: it is that the Undo action is on
  // screen and that pressing it puts the tracks back. A toast that grows to hold
  // its text is fine; one that grows until the action leaves the window has lost
  // the undo.
  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the undo toast keeps its action at 2x on '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} in ${c.$3.name}',
        (tester) async {
      GxL10n.lang = c.$3;
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
      tester.view.physicalSize = c.$1;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr('Close')));
      await tester.pumpAndSettle();
      await tester.tapAt(Offset(c.$1.width / 2, 30));
      await tester.pumpAndSettle();

      final window = Offset.zero & c.$1;
      final label = find.text(trRemoved(12));
      final action = find.text(tr('Undo'));
      final labelRect = label.evaluate().isEmpty
          ? Rect.zero
          : tester.getRect(label);
      final actionRect = action.evaluate().isEmpty
          ? Rect.zero
          : tester.getRect(action);
      // ignore: avoid_print
      print('undo toast ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: label ${labelRect.width.toStringAsFixed(0)}x'
          '${labelRect.height.toStringAsFixed(0)}, undo '
          '${actionRect.width.toStringAsFixed(0)}x'
          '${actionRect.height.toStringAsFixed(0)} at '
          '${actionRect.left.toStringAsFixed(0)}..'
          '${actionRect.right.toStringAsFixed(0)}');

      expect(label, findsOneWidget,
          reason: 'the removal toast is not drawn at ${c.$2}x in ${c.$3.name}');
      expect(action, findsOneWidget,
          reason: 'the undo action is not in the toast at ${c.$2}x');
      expect(actionRect.left, greaterThanOrEqualTo(window.left - 0.5));
      expect(actionRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the undo action runs '
              '${actionRect.right - window.right} px off the window, so the '
              'removal cannot be undone');
      expect(actionRect.bottom, lessThanOrEqualTo(window.bottom + 0.5));
      // Measured and not asserted: the action is 40 tall at 2x, which is
      // Material's own SnackBarAction height rather than a box this app sets.
      // The toast's job is to be reachable and to work; whether its action has to
      // be 44 is a decision about the snackbar, not a fix to slip in here.

      // The point of the toast: pressing it puts the tracks back.
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(lib.playlistById('p1')!.paths.length, 13,
          reason: 'undo did not restore the removed tracks at ${c.$2}x');
    });
  }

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
