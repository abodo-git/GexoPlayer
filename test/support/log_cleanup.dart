import 'dart:io';

import 'package:gexoplayer/core/app_log.dart';
import 'package:path/path.dart' as p;

/// Delete a test's temporary directory, having first closed the log.
///
/// Two different things hold a path when a test ends, and they need different
/// answers.
///
/// The log writes without being awaited - a log line must never be the reason
/// playback fails - so a write of ours can still hold the file. That one is
/// closed, and closing waits for a real end rather than for a delay: a retry
/// against our own handle would pass on a fast runner and fail on a loaded one
/// for exactly the same reason it always did.
///
/// The other holder is not ours. On Windows an indexer or a virus scanner can
/// hold a freshly written file for a moment, and no close of ours can release
/// it; that is why there is a bounded retry here at all. It runs only after the
/// close, so it can never be the mechanism for a handle we own.
///
/// When the retries run out, the two cases are split by evidence rather than by
/// a timeout. If close() said something of ours was still outstanding, that is
/// a real leak and the test fails on it. If it said nothing was, then whatever
/// holds the path is outside this process: the paths are reported and the test
/// passes, because a temp directory left on a runner costs nothing and a test
/// that fails for the operating system's behaviour teaches everyone to distrust
/// the gate.
Future<void> deleteTestDir(Directory dir) async {
  final closed = await GxAppLog.close();
  if (!closed) {
    // A write started in a test zone whose test has ended can never finish.
    // ignore: avoid_print
    print('log writes were still outstanding when the test ended');
  }
  if (!dir.existsSync()) return;

  const attempts = 12;
  for (var attempt = 0; ; attempt++) {
    try {
      dir.deleteSync(recursive: true);
      return;
    } on FileSystemException catch (e) {
      if (attempt >= attempts) {
        final left = <String>[];
        try {
          for (final f in dir.listSync(recursive: true)) {
            left.add(p.relative(f.path, from: dir.path));
          }
        } catch (_) {
          // The listing is a courtesy; the verdict below is the point.
        }
        final survivors = left.isEmpty ? 'nothing listable' : left.join(', ');
        if (!closed) {
          // Our own write never finished: that is a leak, and it is the test's
          // problem rather than the operating system's.
          throw FileSystemException(
            'a log write of ours was still outstanding and the directory is '
            'still held: ${e.message}; still there: $survivors',
            dir.path,
            e.osError,
          );
        }
        // Nothing of ours was open, so the holder is outside this process.
        // ignore: avoid_print
        print('left a temp directory behind; nothing of ours held it '
            '(${e.message}); still there: $survivors');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }
}
