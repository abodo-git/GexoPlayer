import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  test('10k tracks: search, sort, shuffle, library grouping stay fast', () {
    final sw = Stopwatch()..start();
    final pl = GxPlaylist();
    pl.add([
      for (var i = 0; i < 10000; i++)
        GxTrack('/m/$i.mp3', 'Song $i')
          ..artist = 'Artist ${i % 300}'
          ..album = 'Album ${i % 900}'
          ..genre = 'G${i % 20}',
    ]);
    expect(pl.search('artist 7').length, greaterThan(100));
    pl.sortBy(GxSort.artist);
    pl.shuffle = true;
    for (var i = 0; i < 200; i++) {
      pl.next();
    }
    final lib = GxLibrary();
    for (final t in pl.tracks) {
      lib.entries[t.path] = GxEntry(
        t.path,
        t.title,
        artist: t.artist,
        album: t.album,
        genre: t.genre,
      );
    }
    expect(lib.artists().length, 300);
    expect(lib.albums().length, greaterThan(800));
    expect(lib.genres().length, 20);
    expect(lib.folders().length, 1);
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });
}
