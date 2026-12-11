import 'dart:io';

import 'package:path/path.dart' as p;

import 'library.dart' show gxAudioExts;

/// The launch flag that opens the player straight into the tray.
///
/// A real feature rather than a test hook: an app that starts with Windows has
/// no business putting a window in front of the person at login, and the tray
/// is where it belongs until they ask for it. It is also the only way to reach
/// the state he reported - already running, hidden, and a second launch that
/// did nothing - from outside the app, which is what the Windows run needs.
const String gxStartHiddenFlag = '--start-hidden';

/// Whether this launch was asked to start in the tray.
bool startHiddenFlag(List<String> args) => args.contains(gxStartHiddenFlag);

/// The launch flag that runs the app with no audio device at all.
///
/// Not a shipping mode: it is how the close time gets separated from the audio
/// subsystem, because a desktop backend keeps its device open while the engine
/// exists and releasing it is invisible to Dart. Nothing in the interface
/// offers it.
const String gxNoAudioFlag = '--no-audio';

/// Whether this launch asked for no audio device.
bool noAudioFlag(List<String> args) => args.contains(gxNoAudioFlag);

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
