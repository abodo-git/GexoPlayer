import 'dart:io';

import 'package:gexoplayer/core/app_log.dart';

/// Delete a test's temporary directory after the log's writes have finished.
///
/// The log writes without being awaited - a log line must never be the reason
/// playback fails - so a write can still hold the file open when a test ends,
/// and on Windows deleting the directory underneath it fails with "being used
/// by another process". Closing waits for a real end. There is no retry here:
/// a retry is a clock wearing a different hat, and it passes on a fast runner
/// and fails on a loaded one for the same reason it always did.
Future<void> deleteTestDir(Directory dir) async {
  final closed = await GxAppLog.close();
  if (!closed) {
    // A write from a closed test zone can never finish. Say so rather than
    // hanging, and let the delete below be the thing that reports a real
    // handle still being open.
    // ignore: avoid_print
    print('log writes were still outstanding when the test ended');
  }
  if (dir.existsSync()) dir.deleteSync(recursive: true);
}
