import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/lyrics.dart';

/// The case of an .lrc's extension decides whether it is found at all.
///
/// Windows does not distinguish the case of a file name, so this never mattered
/// there. Android and Linux do, and lyric files are published with either
/// spelling: measured on a real directory, a track beside song.LRC returned no
/// lyrics while the same bytes in song.lrc were read.
///
/// What is covered: the two spellings that are actually shipped. A mixed
/// spelling like song.Lrc is still not found, and that is a choice - the fix is
/// one extra stat per track change, and finding any spelling at all means
/// listing the directory on every track change, which a library of fifty
/// thousand tracks would pay for on a network share.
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
  test('a .LRC beside the track is found', () async {
    final dir = Directory.systemTemp.createTempSync('gxcase1');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    File(p.join(dir.path, 'song.LRC')).writeAsStringSync('[00:01.00]upper case\n');

    final l = await GxLyrics.forTrack(track);
    expect(l, isNotNull, reason: 'these bytes are lyrics whatever the case');
    expect(l!.lines.single.text, 'upper case');
  });

  test('a lower-case .lrc wins when both spellings are there', () async {
    // Possible on a case-sensitive filesystem, and the lower-case spelling is
    // the one this app and every tagger writes, so it is the one to trust.
    final dir = Directory.systemTemp.createTempSync('gxcase2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    File(p.join(dir.path, 'song.LRC')).writeAsStringSync('[00:01.00]upper case\n');
    File(p.join(dir.path, 'song.lrc')).writeAsStringSync('[00:01.00]lower case\n');

    final l = await GxLyrics.forTrack(track);
    expect(l!.lines.single.text, 'lower case');
  });

  test('no .lrc in either spelling is still no lyrics', () async {
    final dir = Directory.systemTemp.createTempSync('gxcase3');
    addTearDown(() => dir.deleteSync(recursive: true));
    final track = await _track(dir.path);
    expect(await GxLyrics.forTrack(track), isNull);
  });
}
