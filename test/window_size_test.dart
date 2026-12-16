import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/window_size.dart';

import 'support/log_cleanup.dart';

Future<String> _until(File f, String text) async {
  final end = DateTime.now().add(const Duration(seconds: 3));
  var body = '';
  while (DateTime.now().isBefore(end)) {
    body = await f.exists() ? await f.readAsString() : '';
    if (body.contains(text)) return body;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return body;
}

void main() {
  group('the size to open at', () {
    test('a size saved on a big monitor comes down to the laptop screen', () {
      final s = restoreWindowSize(
        width: 2560,
        height: 1440,
        display: const Size(1366, 768),
      );
      expect(s, const Size(1366, 768),
          reason: 'a window wider than the display opens off its edge');
    });

    test('a sliver comes up to the smallest usable window', () {
      final s = restoreWindowSize(
        width: 100,
        height: 80,
        display: const Size(1920, 1080),
      );
      expect(s, gxMinWindow);
    });

    test('a size that fits is kept exactly', () {
      final s = restoreWindowSize(
        width: 1200,
        height: 800,
        display: const Size(1920, 1080),
      );
      expect(s, const Size(1200, 800));
    });

    test('nothing saved, or nothing usable, is null and not a guess', () {
      expect(restoreWindowSize(), isNull);
      expect(restoreWindowSize(width: 0, height: 0), isNull);
      expect(restoreWindowSize(width: -800, height: 600), isNull);
      expect(restoreWindowSize(width: double.nan, height: 600), isNull);
      expect(restoreWindowSize(width: 800, height: double.infinity), isNull);
    });

    test('a display bigger than the constant is not shrunk to it', () {
      final s = restoreWindowSize(
        width: 4200,
        height: 2300,
        display: const Size(5120, 2880),
      );
      expect(s, const Size(4200, 2300),
          reason: 'the constant guards a file with no display to check it '
              'against; on a 5K monitor it would be a silent shrink');
    });

    test('with no display to ask, the ceiling still holds', () {
      final s = restoreWindowSize(width: 9000, height: 9000);
      expect(s, gxMaxWindow);
    });

    test('a display smaller than the floor does not throw', () {
      final s = restoreWindowSize(
        width: 800,
        height: 600,
        display: const Size(200, 200),
      );
      expect(s, gxMinWindow,
          reason: 'clamp throws on an empty range, so the floor has to win');
    });
  });

  group('the size file', () {
    late Directory dir;
    late File log;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('gx_window_size');
      log = File(p.join(dir.path, 'gexoplayer.log'));
      GxAppLog.useForTesting(log);
    });

    tearDown(() async {
      GxAppLog.file = null;
      await deleteTestDir(dir);
    });

    test('a size written comes back', () async {
      final store = GxWindowSizeStore(File(p.join(dir.path, 'window.json')));
      expect(await store.read(), isNull, reason: 'first launch has no file');
      await store.write(const Size(1280, 720));
      expect(await store.read(), const Size(1280, 720));
    });

    test('a file that is not a size says so instead of guessing', () async {
      final f = File(p.join(dir.path, 'window.json'));
      await f.writeAsString('{"width": "wide", "height": 720}');
      final store = GxWindowSizeStore(f);
      expect(await store.read(), isNull);
      final body = await _until(log, 'WINDOW size file has no usable size');
      expect(body, contains('has no usable size'));
    });

    test('a file that is not JSON at all says so', () async {
      final f = File(p.join(dir.path, 'window.json'));
      await f.writeAsString('not json');
      final store = GxWindowSizeStore(f);
      expect(await store.read(), isNull);
      final body = await _until(log, 'WINDOW size could not be read');
      expect(body, contains('WINDOW size could not be read'));
    });
  });
}
