import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';

import 'support/log_cleanup.dart';

/// The grouping is cached, and the cache is invalidated by the write itself.
///
/// The failure this is written against is not a slow screen: it is a cache keyed
/// on one code path's idea of "changed" while another path writes the same
/// data. The grid keeps showing an album that was renamed, or a folder that was
/// rescanned, and nothing anywhere reports a miss. So every test here writes
/// through a different door - an entry's own setter, the library's edit path, a
/// removal, a restore, a scan - and then asks the grouping.
void main() {
  GxLibrary twoTracks() {
    final l = GxLibrary();
    l.entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'A', artist: 'X', album: 'One');
    l.entries['/m/b.mp3'] = GxEntry('/m/b.mp3', 'B', artist: 'X', album: 'One');
    return l;
  }

  test('a second ask is a cache hit', () {
    final l = twoTracks();
    l.albums();
    final computes = l.groupComputes;
    l.albums();
    l.albums();
    expect(l.groupComputes, computes, reason: 'the grouping was recomputed');
  });

  test('writing an entry through its own setter invalidates it', () {
    final l = twoTracks();
    expect(l.albums().map((a) => a.name), ['One']);
    l.albums();
    final computes = l.groupComputes;

    // The door the cache was not written for: no library method, just the
    // entry object the library handed out.
    final e = l.entries['/m/a.mp3']!;
    e.album = 'Two';

    final albums = l.albums().map((a) => a.name).toList();
    expect(albums, contains('Two'));
    expect(
      l.groupComputes,
      greaterThan(computes),
      reason: 'a write through the entry did not reach the grouping',
    );
  });

  test('every field the grouping reads invalidates it', () {
    // Driven from GxEntry.groupingWriters, not from a list written here: a
    // field added to a grouping and left out of that map is a field this test
    // would otherwise never see, which is the same "someone has to remember"
    // hole one level down from the map itself.
    final l = twoTracks();
    final e = l.entries['/m/a.mp3']!;
    final values = <String, Object?>{
      'title': 'A2',
      'artist': 'Y',
      'album': 'Three',
      'genre': 'Rock',
      'trackNumber': 4,
      'year': 1999,
      'durationMs': 1000,
    };
    expect(
      GxEntry.groupingWriters.keys.toSet(),
      values.keys.toSet(),
      reason: 'the list of grouping inputs and this test have drifted apart',
    );
    for (final entry in GxEntry.groupingWriters.entries) {
      l.albums();
      l.artists();
      l.genres();
      final before = l.groupComputes;
      entry.value(e, values[entry.key]);
      l.albums();
      l.artists();
      l.genres();
      expect(
        l.groupComputes,
        greaterThan(before),
        reason: 'writing ${entry.key} left the groupings stale',
      );
    }
  });

  test('the edit path invalidates it', () {
    final l = twoTracks();
    expect(l.albums().map((a) => a.name), ['One']);
    l.applyEdit('/m/a.mp3', const GxTagEdit(album: 'Edited'));
    expect(l.albums().map((a) => a.name), contains('Edited'));
  });

  test('a removal and its restore invalidate it', () {
    final l = twoTracks();
    expect(l.albums().single.tracks.length, 2);
    final forgotten = l.forgetEntries(['/m/a.mp3']);
    expect(l.albums().single.tracks.length, 1);
    l.restoreEntries(forgotten);
    expect(l.albums().single.tracks.length, 2);
  });

  test('a scan invalidates it', () async {
    final dir = Directory.systemTemp.createTempSync('gxgroup');
    addTearDown(() => deleteTestDir(dir));
    File(p.join(dir.path, 'one.mp3')).writeAsBytesSync(List.filled(16, 0));

    final l = GxLibrary();
    await l.scan(dir);
    final albums = l.albums();
    expect(albums, hasLength(1));
    expect(albums.single.tracks, hasLength(1));

    File(p.join(dir.path, 'two.mp3')).writeAsBytesSync(List.filled(16, 0));
    await l.scan(dir);
    expect(
      l.albums().single.tracks.length,
      2,
      reason: 'the scan added a track and the grouping did not see it',
    );
  });
}
