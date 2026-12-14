import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import 'library.dart' show gxAudioExts;

/// The path of the folder a picker handed back, or null when there is nothing
/// we can walk.
///
/// FilePicker.pickDirectory returns a Uri. On desktop that is `file://` and it
/// converts to a path; on Android it can be `content://`, which has no
/// filesystem path at all - `toFilePath` throws UnsupportedError for every
/// scheme that is not `file`, which is the check this makes instead of testing
/// the scheme by hand. Returning null keeps the decision here and leaves the
/// caller in charge of what to say to the person.
String? folderPathOf(Uri? picked) {
  if (picked == null) return null;
  try {
    return picked.toFilePath();
  } on UnsupportedError {
    return null;
  }
}

/// A folder the platform handed back that has no path we can walk.
///
/// On Android a picked folder can arrive as `content://`, which is a real
/// choice with no filesystem path. That is not a cancellation: the person
/// chose something, and the app has to say it cannot open that kind of folder
/// rather than pretend nothing happened.
class GxFolderUnwalkable implements Exception {
  GxFolderUnwalkable(this.uri);
  final Uri uri;
  @override
  String toString() => 'that folder has no path to walk: $uri';
}

/// A folder the person chose, and the audio files in it.
///
/// One answer to two questions that are one operation: which folder, and what
/// is in it. They were two seams before - a picker returning a path and a
/// listing done by whoever needed the files - and a test could fake the first
/// and still hit the disk through the second, proving half of what it claimed.
/// A folder source answers both, so a test can drive the whole route without a
/// disk, and the shipped one walks the real folder.
class GxFolderPick {
  const GxFolderPick(this.path, this.files, {this.error});

  /// The folder's path, as the picker gave it.
  final String path;

  /// The audio files inside it, recursively.
  final List<String> files;

  /// What the walk could not read, when part of the folder was unreadable.
  ///
  /// The files it did find are still here. A folder half read is a result, not
  /// a failure: one unreadable subfolder must not throw away the hundred files
  /// that could be read, and it must not let the scan decide the rest are gone.
  final String? error;
}

/// The files a walk found, and what it could not read.
typedef GxFolderListing = ({List<String> files, String? error});

/// Ask the platform for a folder and list it.
///
/// [pick] and [list] are there for tests and for a caller that already has the
/// answer; the defaults are the platform picker and a real directory walk.
///
/// The rule this seam was built to: when a path becomes a seam, count what the
/// old path could do, not only what it returned. The walk that used to live
/// inside the scan could say "this part of the folder could not be read" while
/// still returning the files it found; a seam that returned a bare list would
/// have lost that ability silently - nothing fails, the state simply becomes
/// unreachable - so the listing carries its own error instead.
Future<GxFolderPick?> gxPickFolder({
  Future<Uri?> Function()? pick,
  Future<GxFolderListing> Function(String path)? list,
}) async {
  final picked = await (pick ?? FilePicker.pickDirectory)();
  // Nothing picked is the person cancelling: not an error, and not something to
  // report. A picked folder with no path is a different answer and throws.
  if (picked == null) return null;
  final path = folderPathOf(picked);
  if (path == null) throw GxFolderUnwalkable(picked);
  final listed = await (list ?? _listAudio)(path);
  return GxFolderPick(path, listed.files, error: listed.error);
}

/// Every audio file under [path], recursively, and what it could not read.
///
/// One unreadable subfolder is recorded and the walk goes on: the files beside
/// it are still the answer to the question the person asked.
Future<GxFolderListing> _listAudio(String path) async {
  final out = <String>[];
  String? error;
  await for (final e in Directory(path)
      .list(recursive: true, followLinks: false)
      .handleError((Object x) => error ??= '$x')) {
    if (e is File && gxAudioExts.contains(p.extension(e.path).toLowerCase())) {
      out.add(e.path);
    }
  }
  // A root that is not there is not a read failure: the scan asks the disk
  // itself and says the folder went away, which is a different sentence with a
  // different thing to do about it.
  if (error != null && !Directory(path).existsSync()) error = null;
  return (files: out, error: error);
}
