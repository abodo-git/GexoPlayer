import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';

import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// A real library, at a size a person would actually have, built the way the
/// app builds one: files on disk and `scan()`, not rows pushed into the index.
///
/// The numbers here are counts, not clocks. A timing assertion on a shared
/// runner goes red on a slow day and green on a regression that lands on a
/// fast one; a count that doubles is a defect whatever the machine is doing.
void main() {
  const n = 5000;

  late Directory dir;
  late GxLibrary lib;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('gxscale');
    final artists = ['Alpha Trio', 'Beta Quartet', 'Gamma Band', 'Delta Duo'];
    for (var i = 0; i < n; i++) {
      final a = artists[i % artists.length];
      File(p.join(dir.path, '$a - Track ${i.toString().padLeft(4, '0')}.mp3'))
          .writeAsBytesSync(List.filled(64, 0));
    }
    lib = GxLibrary();
    await lib.scan(dir);
  });

  tearDownAll(() async {
    await deleteTestDir(dir);
  });

  test('the library is the size the rest of this file assumes', () {
    expect(lib.entries.length, n);
  });

  test('a keystroke folds nothing once the entries are folded', () {
    GxEntry.folds = 0;
    expect(lib.search('t'), hasLength(n));
    expect(GxEntry.folds, n, reason: 'the first search must fold each entry');

    for (final q in ['tr', 'tra', 'trac', 'track']) {
      GxEntry.folds = 0;
      lib.search(q);
      expect(
        GxEntry.folds,
        0,
        reason: 'the search for "$q" folded ${GxEntry.folds} entries; it used '
            'to fold all $n on every keystroke',
      );
    }
  });

  test('warming the search folds every entry, and the first search then folds '
      'nothing', () {
    // The fold is lazy and one-time, and at fifty thousand tracks it is about
    // 116 ms - measured by the probe - which used to land on the first
    // keystroke. Warmed after the load, the first search costs what every later
    // one does.
    // Cold first: an earlier test in this file has already folded these
    // entries, and a warm cache is the thing this test is meant to produce.
    for (final e in lib.entries.values) {
      e.searchText = null;
    }
    GxEntry.folds = 0;
    lib.warmSearch();
    expect(GxEntry.folds, lib.length,
        reason: 'warming did not fold every entry');
    GxEntry.folds = 0;
    final hits = lib.search('track 00');
    expect(GxEntry.folds, 0,
        reason: 'the search after a warm fold folded ${GxEntry.folds} entries');
    expect(hits, isNotEmpty, reason: 'and it still finds what it found before');
  });

  test('a tag change refolds that entry, and only that entry', () {
    final path = lib.entries.keys.first;
    final oldTitle = lib.entries[path]!.title;
    GxEntry.folds = 0;
    lib.applyEdit(path, const GxTagEdit(title: 'Renamed By Hand'));
    expect(GxEntry.folds, 0, reason: 'a tag edit folds nothing by itself');

    final hits = lib.search('renamed by hand');
    expect(hits, hasLength(1));
    expect(GxEntry.folds, 1, reason: 'the edited entry was not refolded alone');

    // The old title no longer finds it, so the refold is real.
    expect(
      lib.search(oldTitle.toLowerCase()).map((e) => e.title),
      isNot(contains('Renamed By Hand')),
    );
  });

  test('the hit count is honest: no silent cap', () {
    // "a" is in every artist name in this fixture and in the renamed entry,
    // so a search for it matches the whole library.
    final hits = lib.search('a');
    expect(hits, hasLength(lib.entries.length));
    expect(lib.entries.length, n);
  });
}
