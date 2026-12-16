import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A small rotating log file, for the things a person cannot see.
///
/// A Windows build launched from the Start menu has no console, so a
/// debugPrint is written to nowhere. When something goes wrong at playback
/// time the app has to be able to say what, in a file we can point at - which
/// is the difference between a bug that takes three builds and one that takes
/// one.
///
/// Best effort throughout: logging must never be the reason playback fails.
class GxAppLog {
  /// Where the log lives, or null before it has been resolved.
  static File? file;

  /// The file this process writes to, resolved once.
  static Future<File> target() async {
    final cached = file;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    // path_provider hands back a path that may not exist yet on a fresh
    // install; a write into a missing directory fails silently and the log
    // he is being sent to look at would not be there.
    await dir.create(recursive: true);
    return file = File(p.join(dir.path, 'gexoplayer.log'));
  }

  /// For tests: write here instead of the app's support directory.
  static void useForTesting(File f) => file = f;

  /// Rotate at this size. One old file is kept, so the log cannot grow without
  /// bound on a machine nobody looks at.
  static const int maxBytes = 256 * 1024;

  static String _stamp() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  /// Append one line without returning a future.
  ///
  /// For the one place where the process is about to go and an awaited write
  /// would never land: the quit trace. It uses the file the launch line already
  /// resolved, appends in one call, and swallows everything - a log line is
  /// never worth failing an exit over, and this one costs a single small write
  /// on the way out rather than a wait for the disk.
  static void writeSync(String message) {
    debugPrint(message);
    final f = file;
    if (f == null) return;
    try {
      f.writeAsStringSync('${_stamp()} $message\n', mode: FileMode.append);
    } catch (_) {
      // Nothing on the way out may throw.
    }
  }

  /// The writes that have started and not finished.
  ///
  /// [write] returns a future and its callers do not await it, which is the
  /// point: a log line must never be the reason playback fails. But a write
  /// that has not finished still holds the file open, and on Windows deleting
  /// the directory underneath it fails with "being used by another process".
  /// This is how a caller that is about to delete the file waits for the
  /// handle to be gone - for a real end, not for a clock.
  static final Set<Future<void>> _inFlight = {};

  /// Wait until every write started so far has finished. Returns when the
  /// handle is closed, not after a guessed delay.
  ///
  /// The limit is a safety valve, not the mechanism: a future created inside a
  /// test's zone never completes once that zone is closed, and waiting on one
  /// forever would hang the suite instead of failing it. When the limit is
  /// reached the outstanding writes are dropped and reported as unclosed, so
  /// the caller knows the handle may still be open and the next close is not
  /// poisoned by a future that can never finish.
  static Future<bool> close(
      {Duration limit = const Duration(seconds: 5)}) async {
    final deadline = DateTime.now().add(limit);
    while (_inFlight.isNotEmpty) {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        _inFlight.clear();
        return false;
      }
      try {
        await Future.wait(_inFlight.toList()).timeout(left);
      } on TimeoutException {
        _inFlight.clear();
        return false;
      }
    }
    return true;
  }

  /// Append one line, rotating first if the file is full. Never throws.
  static Future<void> write(String message) {
    final done = _append(message);
    _inFlight.add(done);
    done.whenComplete(() => _inFlight.remove(done));
    return done;
  }

  static Future<void> _append(String message) async {
    debugPrint(message);
    try {
      final f = await target();
      try {
        if (await f.exists() && await f.length() > maxBytes) {
          final old = File('${f.path}.1');
          if (await old.exists()) await old.delete();
          await f.rename(old.path);
        }
      } catch (_) {
        // A failed rotation is not a reason to lose the line.
      }
      await f.writeAsString(
        '${_stamp()} $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // Best effort only.
    }
  }
}
