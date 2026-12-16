/// A probe, not a test: a library the size a real person reaches, measured.
///
/// Fifty thousand tracks is a large collection but not an exotic one, and every
/// number here is one a person feels: how long the index takes to build, how
/// long a search takes while they type, how long the queue takes to walk, and
/// how much memory the index holds.
///
/// It is a script rather than a test because the suite runs on every push and a
/// measurement that slow belongs in a cycle someone chooses to run. What it does
/// NOT measure, said here so no one reads the numbers as more than they are:
/// the first frame after launch, and the cost of scrolling the queue. Both need
/// the widget layer and are the next unit; this one is the model underneath it.
///
/// Run: GX_SCALE=1 flutter test test/scale_probe_test.dart
/// It is skipped in the ordinary suite, the way the screenshot tests are: a
/// measurement this slow is a cycle someone chooses, not a tax on every push.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/track.dart';

const _artists = 500;
const _albumsPerArtist = 4;
const _words = [
  'blue', 'amber', 'night', 'morning', 'drive', 'static', 'harbour', 'signal',
  'paper', 'glass', 'river', 'iron', 'salt', 'winter', 'summer', 'quiet',
];

String _title(int i) =>
    '${_words[i % _words.length]} ${_words[(i ~/ 7) % _words.length]} $i';

String _artist(int i) => 'Artist ${i % _artists}';
String _album(int i) => 'Album ${(i ~/ 13) % (_artists * _albumsPerArtist)}';

int _ms(void Function() f) {
  final sw = Stopwatch()..start();
  f();
  sw.stop();
  return sw.elapsedMilliseconds;
}

void main() {
  final count = int.parse(Platform.environment['GX_SCALE_TRACKS'] ?? '50000');
  test('scale probe: $count tracks', () {
    final rssBefore = ProcessInfo.currentRss;

    final lib = GxLibrary();
    final buildMs = _ms(() {
      for (var i = 0; i < count; i++) {
        final path = '/music/${_artist(i)}/${_album(i)}/${_title(i)}.mp3';
        lib.entries[path] = GxEntry(path, _title(i))
          ..artist = _artist(i)
          ..album = _album(i)
          ..durationMs = 180000 + (i % 120) * 1000;
      }
    });

    // A search for something that will not be found, for something that matches a
    // few, and for a word a third of the library carries: the three shapes a
    // person types through.
    // Warmed the way the page warms it after a load: the fold is paid on an
    // idle turn instead of on the first keystroke.
    final warmMs = _ms(lib.warmSearch);
    final none = _ms(() => lib.search('zzzzzznotpresent'));
    final noneAgain = _ms(() => lib.search('zzzzzznotpresent'));
    final few = _ms(() => lib.search('amber 7'));
    final many = _ms(() => lib.search('blue'));

    final tracks = <GxTrack>[];
    final queueMs = _ms(() {
      for (var i = 0; i < count; i++) {
        tracks.add(GxTrack('/music/t$i.mp3', 'Track $i'));
      }
    });
    final pl = GxPlaylist()..tracks.addAll(tracks);
    final walkMs = _ms(() {
      for (var i = 0; i < 1000; i++) {
        pl.next(auto: true);
      }
    });
    final shuffleMs = _ms(() {
      pl.shuffle = true;
      for (var i = 0; i < 1000; i++) {
        pl.next(auto: true);
      }
    });
    // The second thousand, with a thousand tracks already marked heard: the
    // rejection loop a shuffle round uses is the part that can slow down as the
    // round fills.
    final shuffleLateMs = _ms(() {
      for (var i = 0; i < 1000; i++) {
        pl.next(auto: true);
      }
    });

    final rssAfter = ProcessInfo.currentRss;
    String mb(int b) => (b / (1024 * 1024)).toStringAsFixed(1);

    // ignore: avoid_print
  print('scale probe: $count tracks');
    // ignore: avoid_print
  print('  index build            ${buildMs.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  warm the search fold   ${warmMs.toString().padLeft(6)} ms');
  print('  search, no match       ${none.toString().padLeft(6)} ms');
  // The same query again: a scan and a one-time cost look identical in
  // a single reading and mean different things.
  // ignore: avoid_print
  print('  search, no match again ${noneAgain.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  search, few matches    ${few.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  search, many matches   ${many.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  queue build            ${queueMs.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  next x1000, in order   ${walkMs.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  next x1000, shuffled   ${shuffleMs.toString().padLeft(6)} ms');
  // ignore: avoid_print
  print('  next x1000, second     ${shuffleLateMs.toString().padLeft(6)} ms');
    // ignore: avoid_print
  print('  rss ${mb(rssBefore)} MB -> ${mb(rssAfter)} MB '
        '(index and queue together)');
    // ignore: avoid_print
  print('  matches: few ${lib.search('amber 7').length}, '
        'many ${lib.search('blue').length}');
  }, skip: Platform.environment['GX_SCALE'] == null);
}
