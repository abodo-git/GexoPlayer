import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_log.dart';

/// Puts uncaught errors in the log file.
///
/// A Windows build launched from the Start menu has no console, so an exception
/// that escapes a callback, or a build error the framework catches and draws as
/// a red box, is printed to nothing and gone. The log already carries a line per
/// launch; without these two handlers it stays silent through the failures that
/// matter most, which is the case where a person says "it crashed" and there is
/// nothing to read.
///
/// Both handlers keep what was there before. The framework's own reporting
/// still runs, so the red box in debug is unchanged; this adds the line that
/// survives the window being closed.
void installCrashLog() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    logFlutterError(details);
    previous?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    logUncaught(error, stack);
    // false: the platform's own reporting still runs after this.
    return false;
  };
}

/// One line for a build, layout or paint error the framework caught.
void logFlutterError(FlutterErrorDetails details) {
  final where = details.context?.toDescription() ?? 'no context';
  final stack = _short(details.stack);
  // write() is the log; it swallows its own failure.
  unawaited(
    GxAppLog.write(
      'FLUTTER error at $where: ${details.exceptionAsString()}'
      '${stack.isEmpty ? '' : '\n$stack'}',
    ),
  );
}

/// One line for an error nothing else caught.
void logUncaught(Object error, StackTrace stack) {
  final s = _short(stack);
  // write() is the log; it swallows its own failure.
  unawaited(
    GxAppLog.write('UNCAUGHT $error${s.isEmpty ? '' : '\n$s'}'),
  );
}

/// The first frames, which is what names the site; the rest is the framework's
/// own plumbing and would push the useful part out of a log nobody scrolls.
String _short(StackTrace? stack) {
  if (stack == null) return '';
  final lines = stack.toString().trim().split('\n');
  return lines.take(6).join('\n');
}
