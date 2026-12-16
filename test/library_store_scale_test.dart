import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';

import 'support/log_cleanup.dart';

/// What the library costs at the size the plan says SQLite would be for:
/// fifty thousand tracks.
///
/// The numbers are printed, not asserted. A clock on a shared runner goes red
/// on a slow day and green on a regression that lands on a fast one, so what
/// this file holds is the shape of the work - the file is one JSON document,
/// it is decoded whole on every start, and the round trip keeps everything -
/// and it leaves the timings in the log for whoever decides whether an index
/// is warranted.
void main() {
  const n = 50000;

  GxLibrary build() {
    final l = GxLibrary();
    for (var i = 0; i < n; i++) {
      final path = '/music/Artist ${i % 800}/Album ${i % 4000}/Track $i.mp3';
      l.entries[path] = GxEntry(
        path,
        'Track $i',
        artist: 'Artist ${i % 800}',
        album: 'Album ${i % 4000}',
        genre: 'G${i % 30}',
        trackNumber: i % 20,
        durationMs: 180000 + i,
        mtimeMs: 1700000000000 + i,
        addedMs: 1700000000000 + i,
      );
    }
    l.favorites.addAll(l.entries.keys.take(500));
    l.plays.addAll({for (final p in l.entries.keys.take(2000)) p: 3});
    l.recent.addAll(l.entries.keys.take(50));
    return l;
  }

  test('fifty thousand tracks: the document, and the round trip', () async {
    final l = build();
    expect(l.entries.length, n);

    final sw = Stopwatch()..start();
    final json = jsonEncode(l.toJson());
    final encodeMs = sw.elapsedMilliseconds;

    sw
      ..reset()
      ..start();
    final back = GxLibrary.fromJson(jsonDecode(json) as Map<String, dynamic>);
    final decodeMs = sw.elapsedMilliseconds;

    final dir = Directory.systemTemp.createTempSync('gxstore');
    addTearDown(() => deleteTestDir(dir));
    final store = GxLibraryStore(() async => File(p.join(dir.path, 'library.json')));

    sw
      ..reset()
      ..start();
    await store.save(l);
    final saveMs = sw.elapsedMilliseconds;

    sw
      ..reset()
      ..start();
    final loaded = await store.load();
    final loadMs = sw.elapsedMilliseconds;

    // The round trip is the thing that has to hold; the clock is a report.
    expect(back.entries.length, n);
    expect(loaded.entries.length, n);
    expect(loaded.favorites.length, 500);
    expect(loaded.plays.length, 2000);
    expect(loaded.recent.length, 50);

    final sample = loaded.entries.values.first;
    expect(sample.title, isNotEmpty);
    expect(sample.artist, isNotNull);
    expect(sample.durationMs, isNotNull);

    // Grouping is recomputed from scratch whenever the library screen asks,
    // which is the other half of what an index would change.
    sw
      ..reset()
      ..start();
    final albums = loaded.albums();
    final artists = loaded.artists();
    final genres = loaded.genres();
    final groupMs = sw.elapsedMilliseconds;

    // The second ask is a cache hit, and this is the number that matters on a
    // screen that rebuilds while someone types. Printed on every run, so the
    // day a library grows past what the cache can hide, the figure is already
    // in the log.
    sw
      ..reset()
      ..start();
    loaded.albums();
    loaded.artists();
    loaded.genres();
    final cachedMs = sw.elapsedMilliseconds;

    expect(albums.length, greaterThan(3000));
    expect(artists.length, 800);
    expect(genres.length, 30);

    // ignore: avoid_print
    print(
      'SCALE $n tracks: json ${(json.length / 1048576).toStringAsFixed(1)} MB, '
      'encode ${encodeMs}ms, decode ${decodeMs}ms, '
      'save ${saveMs}ms, load ${loadMs}ms, '
      'group ${groupMs}ms (${albums.length} albums, ${artists.length} artists), '
      'group again ${cachedMs}ms',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
