import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';

void main() {
  test('writes one timestamped line, and creates the file', () async {
    final dir = await Directory.systemTemp.createTemp('gxlog');
    final f = File(p.join(dir.path, 'gexoplayer.log'));
    GxAppLog.useForTesting(f);
    await GxAppLog.write('PLAYBACK error on /music/a.mp3: boom');
    final text = await f.readAsString();
    expect(text, contains('PLAYBACK error on /music/a.mp3: boom'));
    expect(text.trim().split('\n'), hasLength(1));
    // Timestamp first, then the message.
    expect(text, matches(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d ')));
    await dir.delete(recursive: true);
  });

  test('rotates once at the size limit and keeps one old file', () async {
    final dir = await Directory.systemTemp.createTemp('gxlog');
    final f = File(p.join(dir.path, 'gexoplayer.log'));
    GxAppLog.useForTesting(f);
    await f.writeAsString('x' * (GxAppLog.maxBytes + 10));
    await GxAppLog.write('after rotation');
    expect(File('${f.path}.1').existsSync(), isTrue);
    final fresh = await f.readAsString();
    expect(fresh, contains('after rotation'));
    expect(fresh.length, lessThan(1000));
    await dir.delete(recursive: true);
  });

  test('an unwritable path never throws', () async {
    GxAppLog.useForTesting(File('/definitely/not/a/dir/gexoplayer.log'));
    await expectLater(GxAppLog.write('nobody can write this'), completes);
  });
}
