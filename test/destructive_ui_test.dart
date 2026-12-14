import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

GxLibrary libWithPlaylists() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)..artist = t.artist;
  }
  l.createPlaylist(
    'Morning',
    paths: ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  l.createPlaylist('Gone', paths: ['/m/zzz/1.mp3'], id: 'pl-gone');
  l.createPlaylist('Empty', paths: [], id: 'pl-empty');
  return l;
}

Color? painted(WidgetTester tester, Finder f) =>
    tester.renderObject<RenderParagraph>(f).text.style?.color;

Future<void> pumpPlayer(WidgetTester tester, GxLibrary lib) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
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
}

Future<void> openSwitcher(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('playlist-chip')));
  await tester.pumpAndSettle();
}

/// Every IconButton on screen must name itself for a screen reader.
void expectLabelledIcons(WidgetTester tester, String screen) {
  for (final b in tester.widgetList<IconButton>(find.byType(IconButton))) {
    expect(
      b.tooltip,
      isNotNull,
      reason: '$screen: an icon button has no tooltip',
    );
  }
  for (final b in tester.widgetList<PopupMenuButton<String>>(
    find.byType(PopupMenuButton<String>),
  )) {
    expect(
      b.tooltip,
      isNotNull,
      reason: '$screen: a menu button has no tooltip',
    );
  }
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('playlist menu delete: danger tone and an icon', (tester) async {
    await pumpPlayer(tester, libWithPlaylists());
    await openSwitcher(tester);
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(painted(tester, find.text('Delete')), modernPalette.dangerText);
  });

  testWidgets('queue menu: clear and remove are destructive and iconic', (
    tester,
  ) async {
    await pumpPlayer(tester, libWithPlaylists());
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);
    expect(painted(tester, find.text('Remove')), modernPalette.dangerText);
    // Close the row menu before opening the page menu. Escape, not a tap in
    // the middle of the screen: the converted menu is held to the window's
    // width, so a tap at (200, 120) lands on one of its own items and starts
    // editing tags instead of dismissing anything.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Clear playlist lives in the top playlist menu now, not the three-dot
    // one: it is destructive, so it sits behind a divider there rather than
    // next to Add files and the sorts.
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_sweep_outlined), findsOneWidget);
    expect(
      painted(tester, find.text('Clear playlist')),
      modernPalette.dangerText,
    );
  });

  testWidgets('selection bar remove: danger tone and an icon', (tester) async {
    await pumpPlayer(tester, libWithPlaylists());
    await tester.longPress(find.text('Gexo Quartet \u00b7 Blue Hour'));
    await tester.pump();
    expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);
    expect(painted(tester, find.text('Remove')), modernPalette.dangerText);
  });

  testWidgets('empty editor delete: danger tone and an icon', (tester) async {
    await pumpPlayer(tester, libWithPlaylists());
    await openSwitcher(tester);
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
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(
      painted(tester, find.text('Delete playlist')),
      modernPalette.dangerText,
    );
  });

  testWidgets('all-missing dialog delete: danger tone and an icon', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = libWithPlaylists();
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gone'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    // Each action names what it acts on: the missing tracks, or the playlist
    // itself. Both carry the danger tone, neither wears the filled accent.
    expect(
      painted(tester, find.text('Delete the whole playlist')),
      modernPalette.dangerText,
    );
    expect(
      painted(tester, find.text('Remove the missing tracks')),
      modernPalette.dangerText,
    );
  });

  testWidgets('icon-only controls are all labelled', (tester) async {
    await pumpPlayer(tester, libWithPlaylists());
    expectLabelledIcons(tester, 'player');
    await openSwitcher(tester);
    expectLabelledIcons(tester, 'playlist switcher');
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    expectLabelledIcons(tester, 'playlist editor');
  });

  testWidgets('library controls are all labelled', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          library: libWithPlaylists(),
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectLabelledIcons(tester, 'library');
  });
}
