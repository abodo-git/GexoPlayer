import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/text_fold.dart';
import 'package:gexoplayer/core/track.dart';


/// The playlist search was the same defect as the library search, one layer
/// down: every keystroke folded every track's title, artist, album and file
/// name again. These are counts, not timings, so a slow machine cannot turn
/// them red and a regression cannot turn them green.
void main() {
  List<GxTrack> fiveThousand() => [
    for (var i = 0; i < 5000; i++)
      GxTrack('/music/library/album${i % 300}/track$i.mp3', 'Track number $i')
        ..artist = 'Artist ${i % 120}'
        ..album = 'Album ${i % 300}',
  ];

  test('a keystroke folds the query and nothing else', () {
    final p = GxPlaylist()..add(fiveThousand());

    // The first search folds the tracks once: that is the cache being built.
    folds = 0;
    final first = p.search('tr');
    expect(folds, 5001, reason: 'the first search folded $folds strings');
    expect(first, hasLength(5000), reason: 'a broad query is not capped');

    // After that, one fold per keystroke: the query itself.
    folds = 0;
    var hits = <int>[];
    for (final q in ['t', 'tr', 'tra', 'trac', 'track', 'track 4']) {
      hits = p.search(q);
    }
    expect(folds, 6, reason: 'six keystrokes folded $folds strings');
    expect(hits, isNotEmpty);

    // And the answer is still right: a query only one track carries.
    folds = 0;
    expect(p.search('Track number 4999'), [4999]);
    expect(folds, 1);
  });

  test('a tag edit refolds that track and only that track', () {
    final tracks = fiveThousand();
    final p = GxPlaylist()..add(tracks);
    p.search('x');
    folds = 0;
    tracks[7].title = 'Renamed seven';
    p.search('x');
    expect(folds, 2, reason: 'a tag edit folded $folds strings');
    expect(p.search('renamed seven'), [7]);
  });

  test('the count is measuring the cache, not something else', () {
    // The control: drop the cache and the next keystroke folds the playlist
    // again, so the count above is the cache's doing.
    final tracks = fiveThousand();
    final p = GxPlaylist()..add(tracks);
    p.search('tr');
    for (final t in tracks) {
      t.searchText = null;
    }
    folds = 0;
    p.search('tr');
    expect(folds, 5001, reason: 'with the cache gone a keystroke folded '
        '$folds strings, so the count does not measure the cache');
  });
}
