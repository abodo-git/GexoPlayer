import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/lyrics.dart';

/// Lyrics that live inside the audio file, not beside it.
///
/// A library ripped in one pass usually has its lyrics in the tags and no .lrc
/// anywhere, so the band stayed empty on files that had lyrics in them. The
/// fallback is the file's own tag, parsed by the same parser, which is what
/// makes an untimed tag show as unsynced lyrics rather than as nothing.
///
/// The fixtures are real files made by ffmpeg here, because the thing under
/// test is the reader against a real tag, not a string this file could make up.
Future<String> _makeTrack(
  String dir, {
  String? lyrics,
  String name = 'a.flac',
  List<String> extra = const [],
}) async {
  final out = '$dir/$name';
  final args = <String>[
    '-hide_banner',
    '-loglevel', 'error',
    '-f', 'lavfi',
    '-i', 'sine=frequency=440:duration=1',
    if (lyrics != null) ...['-metadata', 'lyrics=$lyrics'],
    ...extra,
    '-y', out,
  ];
  final r = await Process.run('ffmpeg', args);
  expect(r.exitCode, 0, reason: 'fixture not made: ${r.stderr}');
  return out;
}

void main() {
  test('a file with lyrics in its tags shows them, unsynced', () async {
    final dir = Directory.systemTemp.createTempSync('gxemb1');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await _makeTrack(dir.path, lyrics: 'first line\nsecond line');

    final l = await GxLyrics.forTrack(path);
    expect(l, isNotNull, reason: 'the file carries lyrics and no .lrc exists');
    expect(l!.synced, isFalse, reason: 'a tag has no timestamps');
    final text = l.lines.map((x) => x.text).join('|');
    expect(text, contains('first line'));
    expect(text, contains('second line'));
  });

  test('an .lrc beside the track still wins over the tag', () async {
    final dir = Directory.systemTemp.createTempSync('gxemb2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await _makeTrack(dir.path, lyrics: 'tag line');
    File(path.replaceAll(RegExp(r'\.flac$'), '.lrc'))
        .writeAsStringSync('[00:01.00]file line\n');

    final l = await GxLyrics.forTrack(path);
    expect(l, isNotNull);
    expect(l!.synced, isTrue, reason: 'the .lrc is the one with timestamps');
    expect(l.lines.single.text, 'file line');
  });

  test('a file with no lyrics anywhere is still no lyrics', () async {
    final dir = Directory.systemTemp.createTempSync('gxemb3');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await _makeTrack(dir.path);
    expect(await GxLyrics.forTrack(path), isNull);
  });

  test('an mp3 USLT frame is not read by this reader, and this says so',
      () async {
    // Found while writing the test above: ffmpeg writes USLT into the mp3
    // (checked with strings on the fixture), and audio_metadata_reader 1.8.1
    // reads lyrics from APE, Vorbis and MP4 tags but has no USLT path in its
    // mp3 container parser. So an mp3 whose lyrics are embedded shows none.
    // This test exists so the day the reader gains that path, the failure says
    // the gap closed rather than looking like a regression.
    final dir = Directory.systemTemp.createTempSync('gxemb4');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await _makeTrack(
      dir.path,
      lyrics: 'mp3 line',
      name: 'a.mp3',
      extra: ['-id3v2_version', '3'],
    );
    expect(await GxLyrics.forTrack(path), isNull,
        reason: 'if this now returns lyrics, the reader learned USLT and the '
            'comment above is stale');
  });
}
