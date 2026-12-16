import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/playlist_picker.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The picker has to behave at both ends: a library with one playlist should
/// not open a sheet that is mostly empty, and a library with many should keep
/// its title and its "new playlist" row where the user can see them.
void main() {
  setUpAll(loadTestFonts);

  GxLibrary libWith(int playlists) {
    final l = GxLibrary();
    for (var i = 0; i < playlists; i++) {
      l.createPlaylist(
        'Playlist ${i + 1}',
        paths: const ['/demo/blue_hour.mp3'],
        id: 'p$i',
      );
    }
    return l;
  }

  Future<GxLibrary> open(
    WidgetTester tester, {
    int playlists = 1,
    Size size = const Size(420, 820),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = libWith(playlists);
    await tester.pumpWidget(
      MaterialApp(
        theme: modernPalette.material(),
        home: Scaffold(
          backgroundColor: modernPalette.windowBg,
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () => GxPlaylistPicker.show(
                  ctx,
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
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return lib;
  }

  double sheetHeight(WidgetTester tester) =>
      tester.getRect(find.byType(BottomSheet)).height;

  testWidgets('one playlist opens a short sheet, not half a screen', (
    tester,
  ) async {
    await open(tester);
    expect(sheetHeight(tester), lessThan(820 * 0.4));
    // Everything the sheet can do is visible without a scroll.
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Playlist 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('pick-new'))).bottom,
      lessThanOrEqualTo(820),
    );
    // A handle, so the sheet can be pushed away without finding the scrim.
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).showDragHandle,
      isTrue,
    );
    // No search field for a list this short.
    expect(find.byKey(const ValueKey('pick-search')), findsNothing);
  });

  testWidgets('a long list keeps its title and its new-playlist row', (
    tester,
  ) async {
    await open(tester, playlists: 14);
    expect(find.byKey(const ValueKey('pick-search')), findsOneWidget);
    // The list scrolls inside the sheet.
    expect(find.text('Playlist 1'), findsOneWidget);
    await tester.drag(find.text('Playlist 1'), const Offset(0, -300));
    await tester.pumpAndSettle();
    // Header and footer stayed put: they are what tell the user what this
    // sheet is doing and how to make a new one. The rows moved.
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Playlist 1'), findsNothing);
    expect(find.text('1 track'), findsWidgets);
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('pick-new'))).bottom,
      lessThanOrEqualTo(820),
    );
    // The sheet is capped rather than growing with the list.
    expect(sheetHeight(tester), lessThanOrEqualTo(820 * 0.7));
  });

  testWidgets('the filter narrows the list and says when nothing matches', (
    tester,
  ) async {
    final lib = await open(tester, playlists: 14);
    await tester.enterText(find.byKey(const ValueKey('pick-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No playlist matches that name'), findsOneWidget);
    expect(find.textContaining('0/14'), findsOneWidget);
    // The way out is still on screen while nothing matches.
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('pick-search')), '12');
    await tester.pumpAndSettle();
    expect(find.text('No playlist matches that name'), findsNothing);
    expect(find.byKey(const ValueKey('pick-p11')), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-p0')), findsNothing);

    // Picking from a filtered list adds to the playlist that was tapped.
    await tester.tap(find.byKey(const ValueKey('pick-p11')));
    await tester.pumpAndSettle();
    expect(lib.playlistById('p11')!.paths, contains('/demo/amber.flac'));
    expect(lib.playlistById('p0')!.paths, isNot(contains('/demo/amber.flac')));
  });

  testWidgets('a short screen still shows the new-playlist row', (
    tester,
  ) async {
    await open(tester, playlists: 14, size: const Size(360, 600));
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('pick-new'))).bottom,
      lessThanOrEqualTo(600),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic opens the same sheet without overflowing', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await open(tester, playlists: 14, size: const Size(320, 640));
    expect(find.text('إضافة إلى قائمة'), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new playlist is named in the dialog, and a taken name is '
      'answered there', (tester) async {
    final lib = await open(tester, playlists: 2);
    await tester.tap(find.byKey(const ValueKey('pick-new')));
    await tester.pumpAndSettle();
    // Nothing to save yet, so Save is off rather than failing after the fact.
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Save'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
    // A name that is already used is answered inside the dialog: a toast here
    // would land under the picker, where nobody can see it.
    await tester.enterText(
      find.byKey(const ValueKey('new-playlist-name')),
      'Playlist 1',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('That name is already used'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    // The typed name is still there to fix.
    expect(find.text('Playlist 1'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('new-playlist-name')),
      'Road trip',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final created = lib.playlists.firstWhere((p) => p.name == 'Road trip');
    expect(created.paths, contains('/demo/amber.flac'));
    // The sheet closes on the create and the toast names where it went.
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('Road trip'), findsOneWidget);
  });

  testWidgets('no playlists at all says so and points at the way out', (
    tester,
  ) async {
    await open(tester, playlists: 0);
    expect(find.text('No playlists yet'), findsOneWidget);
    expect(find.text('Make one below to get started.'), findsOneWidget);
    // The row it points at is on screen, not below a fold.
    expect(find.byKey(const ValueKey('pick-new')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('pick-new'))).bottom,
      lessThanOrEqualTo(820),
    );
    // And the sheet is still short rather than a panel of nothing.
    expect(sheetHeight(tester), lessThan(820 * 0.45));
  });
}
