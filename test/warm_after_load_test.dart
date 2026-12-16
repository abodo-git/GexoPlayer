// The fold happens after the library loads, not on the first keystroke.
//
// The search text of every entry is folded lazily and once. At fifty thousand
// tracks that fold is about 110 ms - measured by test/scale_probe_test.dart -
// and it used to land on the person's first keystroke. The page now warms it in
// a post-frame callback when the store's load returns, so the first search
// costs what every later one does.
//
// What this covers: the page warms the fold after a load through the store,
// with no keystroke. What it does not cover: the clock. The count of folds is
// the claim; the milliseconds are in the probe, where the fixture is.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:path/path.dart' as p;

import 'support.dart';
import 'support/log_cleanup.dart';

void main() {
  setUpAll(loadTestFonts);

  const n = 200;

  testWidgets('the page folds the search text after the library loads, before '
      'any keystroke', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // A library of real entries, handed back by a store the way the app's store
    // hands one back after a load. The file itself is not what this test is
    // about, and a real read never finishes under a widget test's fake clock.
    final dir = Directory.systemTemp.createTempSync('gxwarm');
    addTearDown(() => deleteTestDir(dir));
    for (var i = 0; i < n; i++) {
      File(p.join(
              dir.path,
              'Artist ${i % 7} - Track ${i.toString().padLeft(4, '0')}.mp3'))
          .writeAsBytesSync(List.filled(64, 0));
    }
    final lib = GxLibrary();
    // The scan reads real files, which a widget test's fake clock never
    // finishes: runAsync is what lets the real event loop do it.
    await tester.runAsync(() => lib.scan(dir));
    expect(lib.entries.length, n, reason: 'the fixture has to be the library');
    final store = _LoadedLibrary(lib);

    // The count starts at zero and nothing in this test types.
    GxEntry.folds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          libraryStore: store,
          stateStore: StateStore(file: File(p.join(dir.path, 'state.json'))),
          // persist: true makes the page reach for the app support directory for
          // its tag file, which a test does not have.
          tagsFile: File(p.join(dir.path, 'tags.json')),
        ),
      ),
    );
    // Bounded pumps, not pumpAndSettle: the page keeps its own timers running
    // (the level poll and the scan), so settling never comes. Two frames are
    // what the claim needs - the load's frame, then the one the post-frame
    // callback runs on.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      GxEntry.folds,
      n,
      reason: 'the load returned and the page did not fold the entries: the '
          'first search would fold ${GxEntry.folds == 0 ? 'all $n of them' : 'the rest'} '
          'on the person\'s first keystroke',
    );

    // And it is the cache it claims to be: a later frame folds nothing again.
    GxEntry.folds = 0;
    await tester.pump(const Duration(milliseconds: 200));
    expect(GxEntry.folds, 0,
        reason: 'the warm ran again on a later frame: the fold is meant to be '
            'once, and repeating it would put the cost back on every frame');
  });
}

/// A store that hands back a library already in memory, the way the app's store
/// hands one back once its file has been read.
class _LoadedLibrary extends GxLibraryStore {
  _LoadedLibrary(this.lib) : super(() async => throw StateError('unused'));
  final GxLibrary lib;

  @override
  Future<GxLibrary> load() async => lib;
}
