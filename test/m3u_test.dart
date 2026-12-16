import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/m3u.dart';
import 'package:gexoplayer/core/track.dart';


/// Paths as this machine answers them, compared as the repository writes them:
/// a Windows build returns backslashes and that is the right answer there.
List<String> slashed(Iterable<String> paths) => [
  for (final p in paths) p.replaceAll(r'\', '/'),
];

void main() {
  test('encode writes header, EXTINF lines and paths', () {
    final out = GxM3u.encode([
      GxTrack('/a/b.mp3', 'b'),
      GxTrack('/c/d.mp3', 'd'),
    ]);
    final lines = out.split('\n');
    expect(lines[0], '#EXTM3U');
    expect(lines[1], '#EXTINF:-1,b');
    expect(lines[2], '/a/b.mp3');
    expect(lines[3], '#EXTINF:-1,d');
    expect(lines[4], '/c/d.mp3');
  });

  test('decode skips comments and blank lines', () {
    const content =
        '#EXTM3U\n#EXTINF:-1,x\n\n/songs/x.mp3\n# comment\n/songs/y.mp3\n';
    expect(GxM3u.decode(content), ['/songs/x.mp3', '/songs/y.mp3']);
  });

  test('decode resolves relative paths against base dir', () {
    final out = GxM3u.decode('sub/tune.mp3\n', baseDir: '/music');
    // The resolution is what is measured, not this machine's separator: a
    // Windows build answers with backslashes, which is right there.
    expect(slashed(out), ['/music/sub/tune.mp3']);
  });

  test('decode keeps absolute paths and URLs untouched', () {
    final out = GxM3u.decode(
      '/abs/t.mp3\nhttps://x.example/s.mp3\n',
      baseDir: '/music',
    );
    expect(out, ['/abs/t.mp3', 'https://x.example/s.mp3']);
  });

  test('encode/decode round trip keeps paths', () {
    final tracks = [GxTrack('/m/one.mp3', 'one'), GxTrack('/m/two.mp3', 'two')];
    final decoded = GxM3u.decode(GxM3u.encode(tracks));
    expect(decoded, tracks.map((t) => t.path).toList());
  });

  test('a file URI with an authority: a share on Windows, no path elsewhere',
      () {
    // The importer's sentence says "imported N tracks", which reads as the
    // whole file unless the lines that were dropped are counted somewhere. They
    // are counted here; the screen says the number.
    //
    // What such a line means depends on the platform. On Windows
    // `file://host/x.mp3` is a share - `//host/x.mp3`, the UNC path for
    // `\\host\x.mp3` - which is a real file a playlist can name, so it imports
    // and nothing is lost. On POSIX there is no local path behind it, so it is
    // dropped and counted.
    final report =
        GxM3u.decodeReport('a.mp3\nfile://host/x.mp3\nb.mp3\n');
    if (Platform.isWindows) {
      expect(slashed(report.paths), ['a.mp3', '//host/x.mp3', 'b.mp3'],
          reason: 'a share path is a path here, so it is kept');
      expect(report.unreadable, 0,
          reason: 'the line named a file this machine can reach');
    } else {
      expect(slashed(report.paths), ['a.mp3', 'b.mp3']);
      expect(report.unreadable, 1,
          reason: 'one line named a file:// that has no path to give');
    }
    expect(slashed(GxM3u.decode('a.mp3\nfile://host/x.mp3\nb.mp3\n')),
        slashed(report.paths),
        reason: 'the paths-only answer agrees with the report');
  });

  test('a track whose name carries a line break is left out and counted', () {
    // M3U has no escaping: writing it would put a second, invented path in the
    // file. The export says how many it left out rather than handing over a
    // file that reads as complete.
    final ok = GxTrack('/music/one.mp3', 'One');
    final broken = GxTrack('/music/two\n.mp3', 'Two');
    final report = GxM3u.encodeReport([ok, broken]);
    expect(report.unwritable, 1);
    expect(report.text, contains('/music/one.mp3'));
    expect(report.text, isNot(contains('two')));
    expect(GxM3u.encode([ok, broken]), report.text,
        reason: 'the text-only answer stays what it always was');
  });
}
