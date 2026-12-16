import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/id3_lyrics.dart';
import 'package:gexoplayer/core/lyrics.dart';

import 'package:path/path.dart' as p;

/// Lyrics that live inside the audio file, not beside it.
///
/// A library ripped in one pass usually has its lyrics in the tags and no .lrc
/// anywhere, so the band stayed empty on files that had lyrics in them. The
/// fallback is the file's own tag, parsed by the same parser, which is what
/// makes an untimed tag show as unsynced lyrics rather than as nothing.
///
/// The fixtures are real files made by ffmpeg here, because the thing under
/// test is the reader against a real tag, not a string this file could make up.
/// That matters most for the mp3 cases: ffmpeg writes its lyrics into a TXXX
/// frame whose description is the string "USLT", and no USLT frame at all, so a
/// fixture built to the standard frame would test a shape the tool never makes.
Future<String> _makeTrack(
  String dir, {
  String? lyrics,
  String name = 'a.flac',
  List<String> extra = const [],
}) async {
  final out = p.join(dir, name);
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
List<int> _tag(List<List<int>> frames) {
  final flat = <int>[for (final f in frames) ...f];
  return <int>[
    0x49, 0x44, 0x33, 3, 0, 0,
    (flat.length >> 21) & 0x7F,
    (flat.length >> 14) & 0x7F,
    (flat.length >> 7) & 0x7F,
    flat.length & 0x7F,
    ...flat,
  ];
}

/// One frame: a four-letter id, a plain 32-bit size, no flags, then the body.
List<int> _frame(String id, List<int> body) => <int>[
      ...ascii.encode(id),
      (body.length >> 24) & 0xFF,
      (body.length >> 16) & 0xFF,
      (body.length >> 8) & 0xFF,
      body.length & 0xFF,
      0, 0,
      ...body,
    ];

/// [file] with ffmpeg's own tag replaced by [frames], as a tag writer would.
String _retag(File file, List<List<int>> frames) {
  var audio = file.readAsBytesSync();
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
  final out = File('${file.path}.retag.mp3')
    ..writeAsBytesSync(<int>[..._tag(frames), ...audio]);
  return out.path;
}

List<int> _utf16(String s, {bool little = true}) => <int>[
      0xFF, 0xFE,
      for (final u in s.codeUnits)
        if (little) ...[u & 0xFF, u >> 8] else ...[u >> 8, u & 0xFF],
    ];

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

  test('an mp3 whose lyrics ffmpeg wrote shows them', () async {
    // The real shape, not a hand-built one: a 60-byte tag holding TXXX with
    // description "USLT" and TSSE, and no USLT frame at all. Before this
    // reader knew TXXX, this file showed no lyrics.
    final dir = Directory.systemTemp.createTempSync('gxemb4');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = await _makeTrack(
      dir.path,
      lyrics: 'mp3 line',
      name: 'a.mp3',
      extra: ['-id3v2_version', '3'],
    );

    final l = await GxLyrics.forTrack(path);
    expect(l, isNotNull, reason: 'the lyrics are in the tag; nothing else has '
        'them, and there is no .lrc beside the file');
    expect(l!.lines.map((x) => x.text).join('|'), contains('mp3 line'));
  });

  test('a real USLT frame is read too, and wins over a TXXX one', () async {
    final dir = Directory.systemTemp.createTempSync('gxemb5');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plain = await _makeTrack(dir.path, name: 'plain.mp3');
    final path = _retag(File(plain), [
      _frame('TXXX', <int>[0, ...ascii.encode('USLT'), 0, ...latin1.encode('from txxx')]),
      _frame('USLT', <int>[0, ...ascii.encode('eng'), 0, ...latin1.encode('from uslt')]),
    ]);

    final l = await GxLyrics.forTrack(path);
    expect(l!.lines.map((x) => x.text).join('|'), contains('from uslt'));
    expect(l.lines.map((x) => x.text).join('|'), isNot(contains('from txxx')),
        reason: 'the standard frame is the one a person wrote on purpose');
  });

  test('a TXXX frame about something else is not lyrics', () async {
    // TXXX is the frame for anything a tagger adds. Reading its value without
    // checking the description would put a replay gain number in the lyrics
    // band.
    final dir = Directory.systemTemp.createTempSync('gxemb6');
    addTearDown(() => dir.deleteSync(recursive: true));
    final plain = await _makeTrack(dir.path, name: 'plain.mp3');
    final path = _retag(File(plain), [
      _frame('TXXX',
          <int>[0, ...ascii.encode('REPLAYGAIN_TRACK_GAIN'), 0, ...ascii.encode('-7.3 dB')]),
    ]);
    expect(await GxLyrics.forTrack(path), isNull);
  });

  test('a USLT frame in UTF-16 is decoded, description stepped over', () {
    // The description is not used but has to be stepped over, and under UTF-16
    // its terminator is two bytes wide - the case that reads as garbage when
    // the width is assumed to be one.
    final body = <int>[
      1,
      ...ascii.encode('eng'),
      ..._utf16('desc'),
      0, 0,
      ..._utf16('lyrics here'),
    ];
    expect(embeddedLyricsFromId3v2(Uint8List.fromList(_tag([_frame('USLT', body)]))),
        'lyrics here');
  });

  test('a TXXX frame named LYRICS is read in UTF-16', () {
    final body = <int>[
      1,
      ..._utf16('LYRICS'),
      0, 0,
      ..._utf16('from a tagger'),
    ];
    expect(embeddedLyricsFromId3v2(Uint8List.fromList(_tag([_frame('TXXX', body)]))),
        'from a tagger');
  });
}
