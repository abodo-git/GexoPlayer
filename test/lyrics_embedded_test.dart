import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/id3_lyrics.dart';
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

/// An ID3v2.3 tag holding [frames], with its size written synchsafe.
List<int> _tag(List<int> frames) => <int>[
      0x49, 0x44, 0x33, 3, 0, 0,
      (frames.length >> 21) & 0x7F,
      (frames.length >> 14) & 0x7F,
      (frames.length >> 7) & 0x7F,
      frames.length & 0x7F,
      ...frames,
    ];

/// [file] with a USLT frame carrying [text], as a tag writer would write it.
String _withUslt(File file, String text) {
  final body = <int>[0, ...ascii.encode('eng'), 0, ...latin1.encode(text)];
  final frame = <int>[
    ...ascii.encode('USLT'),
    (body.length >> 24) & 0xFF,
    (body.length >> 16) & 0xFF,
    (body.length >> 8) & 0xFF,
    body.length & 0xFF,
    0, 0,
    ...body,
  ];
  var audio = file.readAsBytesSync();
  // Drop ffmpeg's own tag, so the one written here is the first a player reads.
  if (audio.length > 10 &&
      audio[0] == 0x49 &&
      audio[1] == 0x44 &&
      audio[2] == 0x33) {
    final size = (audio[6] & 0x7F) << 21 |
        (audio[7] & 0x7F) << 14 |
        (audio[8] & 0x7F) << 7 |
        (audio[9] & 0x7F);
    audio = audio.sublist(10 + size);
  }
  final out = File('${file.path}.uslt.mp3')
    ..writeAsBytesSync(<int>[..._tag(frame), ...audio]);
  return out.path;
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

  test('an mp3 whose lyrics are in a USLT frame shows them too', () async {
    // audio_metadata_reader 1.8.1 reads lyrics from APE, Vorbis and MP4 tags
    // and has no USLT path in its mp3 parser, so the frame is read by
    // lib/core/id3_lyrics.dart. ffmpeg writes TXXX for "-metadata lyrics", so
    // the USLT frame here is written to the ID3v2.3 spec by this test - the
    // same bytes a tag writer would produce.
    final dir = Directory.systemTemp.createTempSync('gxemb4');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plain = await _makeTrack(
      dir.path,
      name: 'plain.mp3',
      extra: ['-id3v2_version', '3'],
    );
    final path = _withUslt(File(plain), 'mp3 line');

    final l = await GxLyrics.forTrack(path);
    expect(l, isNotNull, reason: 'the frame is there; the loader must read it');
    expect(l!.lines.map((x) => x.text).join('|'), contains('mp3 line'));
  });

  test('a USLT frame in UTF-16 is decoded, description stepped over', () {
    // The description is not used but has to be stepped over, and under UTF-16
    // its terminator is two bytes wide - the case that reads as garbage when
    // the width is assumed to be one.
    final body = <int>[
      1,
      ...ascii.encode('eng'),
      0xFF, 0xFE, 0x00, 0x00, // empty description, UTF-16 with BOM
      0xFF, 0xFE,
      for (final unit in 'lyrics here'.codeUnits) ...[unit & 0xFF, unit >> 8],
    ];
    final frame = <int>[
      ...ascii.encode('USLT'),
      (body.length >> 24) & 0xFF,
      (body.length >> 16) & 0xFF,
      (body.length >> 8) & 0xFF,
      body.length & 0xFF,
      0, 0,
      ...body,
    ];
    expect(usltFromId3v2(Uint8List.fromList(_tag(frame))), 'lyrics here');
  });
}
