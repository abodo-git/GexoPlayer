// An .lrc that exists and cannot be read is not the same as no .lrc.
//
// On screen they must look the same - the band is empty either way, and there
// is nothing the person could do about a permission error from inside the
// player. What was wrong is that the difference was lost entirely: a library
// whose lyrics do not show had no way to say whether the file was missing, or
// empty, or there and unreadable.
//
// What this does not cover: the display side. This is the loader's half only.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/lyrics.dart';

void main() {
  test('a missing .lrc is absent, and says nothing', () async {
    final dir = Directory.systemTemp.createTempSync('gxlrc1');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = File(p.join(dir.path, 'log.txt'));
    GxAppLog.useForTesting(log);

    expect(await GxLyrics.forTrack(p.join(dir.path, 'a.mp3')), isNull);
    expect(log.existsSync() ? log.readAsStringSync() : '', isEmpty,
        reason: 'no lyrics is not an event');
  });

  test('an unreadable .lrc is still no lyrics, and the log names the file',
      () async {
    final dir = Directory.systemTemp.createTempSync('gxlrc2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = File(p.join(dir.path, 'log.txt'));
    GxAppLog.useForTesting(log);
    final lrc = File(p.join(dir.path, 'b.lrc'))..writeAsStringSync('[00:01.00]hi\n');
    // Unreadable rather than missing: the file is there, the read is refused.
    final chmod = await Process.run('chmod', ['000', lrc.path]);
    expect(chmod.exitCode, 0, reason: 'the test needs the file unreadable');
    addTearDown(() => Process.run('chmod', ['644', lrc.path]));
    // Root ignores the mode bits; skip rather than assert something untrue.
    final readable = await lrc.readAsString().then((_) => true, onError: (_) => false);
    if (readable) return;

    expect(await GxLyrics.forTrack(p.join(dir.path, 'b.mp3')), isNull,
        reason: 'the band is empty, which is right');
    // The log line is written without being awaited, so give it a turn.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final text = log.readAsStringSync();
    expect(text, contains('LYRICS'));
    expect(text, contains('b.lrc'),
        reason: 'the line has to name the file that could not be read');
  });

  test('an empty .lrc is absent, and says nothing', () async {
    final dir = Directory.systemTemp.createTempSync('gxlrc3');
    addTearDown(() => dir.deleteSync(recursive: true));
    final log = File(p.join(dir.path, 'log.txt'));
    GxAppLog.useForTesting(log);
    File(p.join(dir.path, 'c.lrc')).writeAsStringSync('');
    expect(await GxLyrics.forTrack(p.join(dir.path, 'c.mp3')), isNull);
    expect(log.existsSync() ? log.readAsStringSync() : '', isEmpty,
        reason: 'an empty file is no lyrics, not a failure');
  });
}
