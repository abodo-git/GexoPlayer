import 'dart:io';

import 'package:path/path.dart' as p;

import 'library.dart' show gxAudioExts;

/// Audio files passed on the command line ("Open with", drag onto the exe).
/// Non-audio and missing paths are dropped; file:// URIs are accepted.
List<String> audioFromArgs(List<String> args, {bool Function(String)? exists}) {
  final ok = exists ?? (String f) => File(f).existsSync();
  final out = <String>[];
  for (final a in args) {
    var path = a;
    if (a.startsWith('file://')) {
      try {
        path = Uri.parse(a).toFilePath();
      } catch (_) {
        // error carries nothing: an argument that will not parse as a file URI
        // is not one of our paths, and it is dropped by the same rule that
        // drops every non-audio argument; nobody can act on the parse error.
        continue;
      }
    }
    if (path.startsWith('-')) continue;
    if (!gxAudioExts.contains(p.extension(path).toLowerCase())) continue;
    if (!ok(path)) continue;
    if (!out.contains(path)) out.add(path);
  }
  return out;
}
