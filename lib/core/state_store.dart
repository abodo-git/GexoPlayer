import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_log.dart';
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

  /// The queue lives in its own file, beside the state.
  ///
  /// Pressing next changes the index and nothing else, and the queue is the
  /// only large part of the state: a 5,000-track queue is 203 KB, so rewriting
  /// it on every track advance is 203 KB of disk per track. The queue file is
  /// written when the queue itself changes; the small file carries the index
  /// and the position.
  static const queueFileName = 'gexoplayer_queue.json';

  /// Bytes written, and how many writes, split by file. Read by the tests that
  /// guard what a track advance costs; nothing else reads them.
  int bytesWritten = 0;
  int stateWrites = 0;
  int queueWrites = 0;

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

  /// The saved tray choice, read on its own, for the same reason the title bar
  /// is: the window is hidden before the first frame or not at all, and that is
  /// earlier than the state load.
  static Future<bool> savedStartInTray({File? file}) async {
    try {
      final f =
          file ??
          File(p.join((await getApplicationSupportDirectory()).path, fileName));
      if (!await f.exists()) return false;
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) return raw['startInTray'] == true;
    } catch (_) {
      // Best-effort: an unreadable file is the state load's problem to report.
    }
    return false;
  }

  /// The queue as last read or written, so a save can tell whether the queue
  /// changed at all.
  List<String>? _queue;

  /// A queue file that is there but unreadable. That is damage, not the old
  /// format, and it has to be reported rather than look like a fresh install.
  bool _queueDamaged = false;

  Future<File> _target() async {
    final cached = _file;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    return _file = File(p.join(dir.path, fileName));
  }

  Future<File> _queueTarget() async {
    final f = await _target();
    return File(p.join(f.parent.path, queueFileName));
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
      Map<String, dynamic>? raw;
      try {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is Map<String, dynamic>) {
          raw = decoded;
        } else {
          loadError = 'not a state file';
        }
      } catch (e) {
        loadError = '$e';
      }
      if (raw == null) {
        asidePath = await moveAside(f);
        return GxPlayerState();
      }

      // The queue file wins when it is there and readable. A queue file that
      // is missing or unreadable falls back to the copy inside the state file,
      // which is what an interrupted migration leaves behind.
      final fromState = raw['tracks'] is List
          ? (raw['tracks'] as List).whereType<String>().toList()
          : <String>[];
      _queueDamaged = false;
      var tracks = await _readQueue();
      final oldFormat = fromState.isNotEmpty;
      if (_queueDamaged && !oldFormat) {
        loadError = 'the queue file could not be read';
      }
      tracks ??= fromState;

      final state = GxPlayerState.fromJson(raw)..tracks = tracks;
      // fromJson checks the index against the tracks in the map it was given,
      // and a migrated state file no longer carries them, so the index is put
      // back here against the queue we actually have.
      final savedIndex = raw['index'];
      if (savedIndex is int && savedIndex >= 0 && savedIndex < tracks.length) {
        state.index = savedIndex;
      }

      // A state file that still carries the queue is the old format. Finish
      // the migration here, and in this order: the queue file first, the
      // small state file only after that write succeeded. An interruption
      // between the two leaves the old file whole, so the next launch reads
      // the same queue and tries again.
      if (oldFormat) {
        final ok = await _writeQueue(tracks);
        if (ok) await _writeState(state);
      }
      _queue = List<String>.of(tracks);
      return state;
    } catch (e) {
      loadError ??= '$e';
    } finally {
      release('loading');
    }
    return GxPlayerState();
  }

  /// The queue file's contents, or null when it is absent or unreadable.
  Future<List<String>?> _readQueue() async {
    try {
      final q = await _queueTarget();
      if (!await q.exists()) return null;
      final decoded = jsonDecode(await q.readAsString());
      if (decoded is! List) {
        _queueDamaged = true;
        return null;
      }
      return decoded.whereType<String>().toList();
    } catch (_) {
      _queueDamaged = true;
      return null;
    }
  }

  Future<bool> _writeQueue(List<String> tracks) async {
    try {
      final q = await _queueTarget();
      final body = jsonEncode(tracks);
      await writeAtomic(q, body);
      bytesWritten += body.length;
      queueWrites++;
      _queue = List<String>.of(tracks);
      return true;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('QUEUE not saved, a restart restores the queue '
          'from the last save that landed: $e'));
      return false;
    }
  }

  /// Writes the settings, and does not swallow a failure.
  ///
  /// This used to be "best effort only": the exception died here, so the call
  /// site could not tell a save that landed from one that did not, and a
  /// person's volume, speed and EQ reverted on the next launch with nothing
  /// said. The queue write beside it has always logged; the settings write is
  /// the same news and now says so - in the log, and to the caller.
  Future<void> _writeState(GxPlayerState s) async {
    try {
      final f = await _target();
      final json = s.toJson()..remove('tracks');
      final body = jsonEncode(json);
      await writeAtomic(f, body);
      bytesWritten += body.length;
      stateWrites++;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('STATE not saved, a restart restores the '
          'settings from the last save that landed: $e'));
      rethrow;
    }
  }

  /// The session's queue beside the live file, for a restore that never
  /// finished. The saved position stays where it is.
  Future<void> saveRecovery(GxPlayerState s) async {
    try {
      final f = await _target();
      final dest = File('${f.path}.recovery');
      await writeAtomic(dest, jsonEncode(s.toJson()));
      // write() is the log; it swallows its own failure. debugPrint here went
      // to nowhere in a shipped build, and this is the write that only happens
      // when the live file could not be read - the session is the only copy.
      unawaited(GxAppLog.write('RECOVERY state written: ${dest.path}'));
    } catch (e) {
      // The live file could not be read and now the recovery copy could not be
      // written either: this session's position and queue are only in memory.
      unawaited(GxAppLog.write(
          'RECOVERY state not written, this session is memory only: $e'));
    }
  }

  Future<void> save(GxPlayerState s) async {
    if (!admitWrite('player state')) return;
    // The queue first, and only when it changed: a track advance changes the
    // index, so it must not touch the queue file at all.
    final known = _queue;
    if (known == null || !listEquals(known, s.tracks)) {
      final ok = await _writeQueue(s.tracks);
      if (!ok) return;
    }
    await _writeState(s);
  }
}
