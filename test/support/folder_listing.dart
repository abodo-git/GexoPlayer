import 'dart:io';

import 'package:gexoplayer/core/folder_pick.dart';

/// A folder source answer built from a real folder.
///
/// Tests fake the picker, never the disk underneath it: a listing that names a
/// path the disk does not have would let a fake produce a state the shipped
/// source cannot, and a test built on it proves nothing about the app. The
/// check runs in debug, which is where tests run, so a wrong fixture name
/// fails loudly instead of passing as an assertion about the code.
GxFolderPick listedFolder(Directory dir, {String? error}) {
  final files = [
    for (final f in dir.listSync(recursive: true).whereType<File>()) f.path,
  ];
  for (final f in files) {
    if (!File(f).existsSync()) {
      throw StateError('the listing names a path that is not there: $f');
    }
  }
  return GxFolderPick(dir.path, files, error: error);
}
