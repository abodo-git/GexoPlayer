import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/crash_log.dart';

import 'support/log_cleanup.dart';

/// Waits for [text] to appear in [f], which is written asynchronously.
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
  late Directory dir;
  late File log;
  late FlutterExceptionHandler? previous;
  late ErrorCallback? previousPlatform;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('gx_crash_log');
    log = File(p.join(dir.path, 'gexoplayer.log'));
    GxAppLog.useForTesting(log);
    previous = FlutterError.onError;
    previousPlatform = PlatformDispatcher.instance.onError;
  });

  tearDown(() async {
    FlutterError.onError = previous;
    PlatformDispatcher.instance.onError = previousPlatform;
    GxAppLog.file = null;
    // The log writes without awaiting - that is the point of it, a log line
    // must never be the reason playback fails - so a write can still hold the
    // file when the test ends. deleteTestDir closes the log first and then
    // deletes, and a directory still held after that reports the path itself.
    await deleteTestDir(dir);
  });

  test('a framework error the log had never seen gets a line', () async {
    expect(await log.exists() ? await log.readAsString() : '', isEmpty);
    logFlutterError(
      FlutterErrorDetails(
        exception: StateError('boom in the build'),
        context: ErrorDescription('building the player page'),
        stack: StackTrace.current,
      ),
    );
    final body = await _until(log, 'FLUTTER error');
    expect(body, contains('FLUTTER error at building the player page'));
    expect(body, contains('boom in the build'));
    expect(body, contains('crash_log_test.dart'));
  });

  test('an error nothing caught gets a line with its first frames', () async {
    logUncaught(ArgumentError('nothing was listening'), StackTrace.current);
    final body = await _until(log, 'UNCAUGHT');
    expect(body, contains('UNCAUGHT Invalid argument(s): nothing was listening'));
    expect(body, contains('crash_log_test.dart'));
  });

  test('installing keeps the handler that was already there', () async {
    var previousRan = false;
    FlutterError.onError = (_) => previousRan = true;
    installCrashLog();
    final installed = FlutterError.onError!;
    installed(
      FlutterErrorDetails(
        exception: StateError('reported through the installed handler'),
      ),
    );
    final body = await _until(log, 'FLUTTER error');
    expect(body, contains('reported through the installed handler'));
    expect(previousRan, isTrue,
        reason: 'the framework\'s own reporting must still run');
    expect(PlatformDispatcher.instance.onError, isNotNull);
  });
}
