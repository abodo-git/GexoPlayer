import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'atomic_file.dart';
import 'state.dart';
import 'write_gate.dart';

/// Loads/saves [GxPlayerState] as JSON in the app support directory.
/// All I/O is best-effort: persistence must never break playback.
class StateStore with GxWriteGate {
  File? _file;

  Future<File> _target() async {
    final cached = _file;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    return _file = File(p.join(dir.path, 'gexoplayer_state.json'));
  }

  /// For tests: use a fixed file instead of the app support directory.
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
