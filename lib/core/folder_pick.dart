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

/// A folder the person chose, and the audio files in it.
///
/// One answer to two questions that are one operation: which folder, and what
/// is in it. They were two seams before - a picker returning a path and a
/// listing done by whoever needed the files - and a test could fake the first
/// and still hit the disk through the second, proving half of what it claimed.
/// A folder source answers both, so a test can drive the whole route without a
/// disk, and the shipped one walks the real folder.
class GxFolderPick {
  const GxFolderPick(this.path, this.files);

  /// The folder's path, as the picker gave it.
  final String path;

  /// The audio files inside it, recursively.
  final List<String> files;
}

/// Ask the platform for a folder and list it.
///
/// [pick] and [list] are there for tests and for a caller that already has the
/// answer; the defaults are the platform picker and a real directory walk.
Future<GxFolderPick?> gxPickFolder({
  Future<Uri?> Function()? pick,
  Future<List<String>> Function(String path)? list,
}) async {
  final picked = await (pick ?? FilePicker.pickDirectory)();
  final path = folderPathOf(picked);
  if (path == null) return null;
  final files = await (list ?? _listAudio)(path);
  return GxFolderPick(path, files);
}

/// Every audio file under [path], recursively.
Future<List<String>> _listAudio(String path) async {
  final out = <String>[];
  await for (final e
      in Directory(path).list(recursive: true, followLinks: false)) {
    if (e is File && gxAudioExts.contains(p.extension(e.path).toLowerCase())) {
      out.add(e.path);
    }
  }
  return out;
}
