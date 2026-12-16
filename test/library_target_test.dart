import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/saved_playlist.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// Opening the library from an empty playlist carries that playlist, so the
/// destination is answered before the first tap.
void main() {
  setUpAll(loadTestFonts);

  GxLibrary libWithTarget() {
    final l = GxLibrary();
    void add(String path, String title, String artist, String album, int n) {
      l.entries[path] = GxEntry(
        path,
        title,
        artist: artist,
        album: album,
        trackNumber: n,
        durationMs: 200000,
      );
    }

    add('/m/a/1.mp3', 'Blue Hour', 'Gexo Quartet', 'Tone Poems', 1);
    add('/m/a/2.mp3', 'Amber', 'Gexo Quartet', 'Tone Poems', 2);
    add('/m/b/1.mp3', 'Night Drive', 'Neon Harbor', 'After Dark', 1);
    l.createPlaylist('Morning', paths: const [], id: 'p1');
    l.createPlaylist('Night shift', paths: const [], id: 'p2');
    return l;
  }

  Future<void> pumpLib(
    WidgetTester tester,
    GxLibrary lib, {
    GxSavedPlaylist? target,
  }) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          targetPlaylist: target,
          coverLoader: (path) async => null,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the chip names the playlist the library was opened for', (
    tester,
  ) async {
    final lib = libWithTarget();
    await pumpLib(tester, lib, target: lib.playlistById('p1'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('lib-target-chip')),
        matching: find.textContaining('Morning'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no chip when the library is opened normally', (tester) async {
    final lib = libWithTarget();
    await pumpLib(tester, lib);
    expect(find.byKey(const ValueKey('lib-target-chip')), findsNothing);
  });

  testWidgets('adding from the library goes straight to the playlist', (
    tester,
  ) async {
    final lib = libWithTarget();
    await pumpLib(tester, lib, target: lib.playlistById('p1'));
    // Start a selection from a track's menu, inside an album.
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    // No picker: it went to the playlist named on the chip.
    expect(find.byKey(const ValueKey('pick-p2')), findsNothing);
    expect(lib.playlistById('p1')!.length, greaterThan(0));
    // The sheet closes on the add: a toast raised under it would be invisible.
    expect(find.byType(BottomSheet), findsNothing);
    final bar = tester.getRect(find.byType(SnackBar));
    expect(bar.top, greaterThan(600));
  });

  testWidgets('tapping the chip changes the destination', (tester) async {
    final lib = libWithTarget();
    await pumpLib(tester, lib, target: lib.playlistById('p1'));
    await tester.tap(find.byKey(const ValueKey('lib-target-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-p2')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('lib-target-chip')),
        matching: find.textContaining('Night shift'),
      ),
      findsOneWidget,
    );
    // Changing the destination does not add anything by itself.
    expect(lib.playlistById('p2')!.length, 0);
  });
}
