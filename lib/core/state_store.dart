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

  Future<GxPlayerState> load() async {
    hold('loading');
    try {
      final f = await _target();
      if (!await f.exists()) return GxPlayerState();
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map<String, dynamic>) return GxPlayerState.fromJson(raw);
    } catch (_) {
      // Corrupt or unreadable state: start fresh.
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
