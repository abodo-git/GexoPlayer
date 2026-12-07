import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'atomic_file.dart';
import 'state.dart';
import 'write_gate.dart';

/// Loads/saves [GxPlayerState] as JSON in the app support directory.
/// All I/O is best-effort: persistence must never break playback.
class StateStore with GxWriteGate {
  File? _file;

  /// The state file's name. Named here because one other reader wants it
  /// before the state itself is loaded.
  static const fileName = 'gexoplayer_state.json';

  /// The saved title-bar choice, read on its own.
  ///
  /// The frame has to be right before the first frame is drawn: a window that
  /// opens with a title bar and then loses it is worse than either frame. That
  /// is earlier than the state load, so this reads the one key and nothing
  /// else. Any failure means the app's own frame, which is the default.
  static Future<bool> savedNativeTitleBar({File? file}) async {
    try {
      final f =
          file ??
          File(p.join((await getApplicationSupportDirectory()).path, fileName));
      if (!await f.exists()) return false;
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) return raw['nativeTitleBar'] == true;
    } catch (_) {
      // Best-effort: an unreadable file is the state load's problem to report.
    }
    return false;
  }

  Future<File> _target() async {
    final cached = _file;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    return _file = File(p.join(dir.path, fileName));
  }

  /// For tests: use a fixed file instead of the app support directory.
  // An initializing formal is not available here: the parameter is named, and
  // a named parameter cannot be private, so `this._file` would not compile.
  // ignore: prefer_initializing_formals
  StateStore({File? file}) : _file = file;

  String? loadError;
  String? asidePath;

  Future<GxPlayerState> load() async {
    hold('loading');
    loadError = null;
    asidePath = null;
    try {
      final f = await _target();
      if (!await f.exists()) return GxPlayerState();
      try {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map<String, dynamic>) return GxPlayerState.fromJson(raw);
        loadError = 'not a state file';
      } catch (e) {
        loadError = '$e';
      }
      asidePath = await moveAside(f);
    } catch (e) {
      loadError ??= '$e';
    } finally {
      release('loading');
    }
    return GxPlayerState();
  }

  /// The session's queue beside the live file, for a restore that never
  /// finished. The saved position stays where it is.
  Future<void> saveRecovery(GxPlayerState s) async {
    try {
      final f = await _target();
      final dest = File('${f.path}.recovery');
      await writeAtomic(dest, jsonEncode(s.toJson()));
      debugPrint('RECOVERY state written: ${dest.path}');
    } catch (_) {}
  }

  Future<void> save(GxPlayerState s) async {
    if (!admitWrite('player state')) return;
    try {
      final f = await _target();
      await writeAtomic(f, jsonEncode(s.toJson()));
    } catch (_) {
      // Best-effort only.
    }
  }
}
