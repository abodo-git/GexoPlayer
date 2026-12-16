import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/lyrics.dart';

/// An .lrc has no declared encoding, and the tools that write one beside an
/// album use the system code page. The reader used to call readAsString, which
/// is a strict UTF-8 read: on an Arabic .lrc saved by an Arabic Windows it threw,
/// the throw was caught and logged, and the person saw an empty lyrics band for a
/// file full of lyrics. The same failure the playlist importer had, on the same
/// class of file, and fixed the same way - read the bytes, and decide between
/// UTF-8, cp1256 and latin-1 by what the reading produces.
///
/// These are real files beside a real track made by ffmpeg, because the thing
/// under test is what a person's disk looks like, not what a string can be made
/// to say.
Future<String> _track(String dir) async {
  final out = p.join(dir, 'song.flac');
  final r = await Process.run('ffmpeg', [
    '-hide_banner', '-loglevel', 'error', '-f', 'lavfi',
    '-i', 'sine=frequency=440:duration=1', '-y', out,
  ]);
  expect(r.exitCode, 0, reason: 'fixture not made: ${r.stderr}');
  return out;
}

void main() {
  test('an Arabic .lrc saved in cp1256 is read as Arabic', () async {
    final dir = Directory.systemTemp.createTempSync('gxenc1');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    // "كلمات الأغنية" in cp1256, byte for byte as an Arabic Windows writes it.
    const arabic = 'كلمات الأغنية';
    final line = <int>[
      ...ascii.encode('[00:01.00]'),
      0xdf, 0xe1, 0xe3, 0xc7, 0xca, 0x20, 0xc7, 0xe1, 0xc3, 0xdb, 0xe4, 0xed, 0xc9,
    ];
    File(track.replaceAll(RegExp(r'\.flac$'), '.lrc'))
        .writeAsBytesSync(<int>[...line, 0x0D, 0x0A]);

    final l = await GxLyrics.forTrack(track);
    expect(l, isNotNull, reason: 'a strict UTF-8 read of these bytes throws, '
        'and the throw used to become an empty band');
    expect(l!.lines.single.text, arabic);
    expect(l.synced, isTrue);
  });

  test('a Latin-1 .lrc keeps its accented letters', () async {
    final dir = Directory.systemTemp.createTempSync('gxenc2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    // "Été à Paris" in latin-1: high bytes, but not Arabic ones, so the reading
    // has to stay latin-1 rather than being taken for cp1256.
    final line = <int>[
      ...ascii.encode('[00:02.00]'),
      0xC9, ...ascii.encode('t'), 0xE9, 0x20, 0xE0, 0x20,
      ...ascii.encode('Paris'),
    ];
    File(track.replaceAll(RegExp(r'\.flac$'), '.lrc'))
        .writeAsBytesSync(line);

    final l = await GxLyrics.forTrack(track);
    expect(l!.lines.single.text, 'Été à Paris');
  });

  test('a UTF-8 .lrc with a byte order mark and CRLF keeps its first line',
      () async {
    // The other shape Windows writes: Notepad's UTF-8 with a BOM and CRLF. The
    // BOM must not eat the first timestamp.
    final dir = Directory.systemTemp.createTempSync('gxenc3');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    File(track.replaceAll(RegExp(r'\.flac$'), '.lrc')).writeAsBytesSync(<int>[
      0xEF, 0xBB, 0xBF,
      ...utf8.encode('[00:01.00]first\r\n[00:05.00]second\r\n'),
    ]);

    final l = await GxLyrics.forTrack(track);
    expect(l!.lines.length, 2, reason: 'the BOM must not swallow line one');
    expect(l.lines.first.text, 'first');
    expect(l.lines.first.time, const Duration(seconds: 1));
  });
}
