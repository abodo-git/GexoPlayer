import 'dart:isolate';
import 'dart:typed_data';

import 'dart:io';

import '../core/metadata.dart';

/// The app's one cover pipeline: a memory cache keyed by file path, one read
/// per path, decoded off the UI thread, and a bounded number of entries.
///
/// The album grid and the queue rows both read through this. A queue can hold
/// hundreds of rows, and decoding full-size art per row per frame is how a list
/// like this starts to stutter; so a read is started at most once per path
/// (test/comment_guarantees_test.dart), a
/// missing cover is remembered as missing, and the cache drops its oldest
/// entries rather than growing without limit.
///
/// UNPROVEN ON A DEVICE. Every check so far ran in the widget harness, where
/// the loader is either injected or fed a small fixture: real decode times,
/// real file reads on a phone's storage, and what a folder of 300 tagged files
/// does to the first scroll are all unknown. This is the first thing to
/// measure when the app runs on real hardware - see `test/cover_cache_test.dart`
/// for the numbers that do exist.
class GxCoverCache {
  GxCoverCache({this.loader, this.maxEntries = 160});

  /// Injected by tests and screenshots. When null the cover is read from the
  /// file itself.
  final Future<Uint8List?> Function(String path)? loader;
  final int maxEntries;

  final Map<String, Future<Uint8List?>> _pending = {};
  final Map<String, Uint8List?> _done = {};

  /// True once this path has been read, whether or not it had a cover.
  bool knows(String path) => _done.containsKey(path);

  /// The bytes, when they are already known. Null means "not read yet" or
  /// "no cover"; use [knows] to tell the two apart.
  Uint8List? peek(String path) => _done[path];

  Future<Uint8List?> read(String path) {
    if (_done.containsKey(path)) return Future.value(_done[path]);
    final pending = _pending[path];
    if (pending != null) return pending;
    final f = _load(path);
    _pending[path] = f;
    return f;
  }

  Future<Uint8List?> _load(String path) async {
    Uint8List? bytes;
    try {
      final custom = loader;
      if (custom != null) {
        bytes = await custom(path);
      } else if (File(path).existsSync()) {
        bytes = await Isolate.run(() => GxMetadata.readSync(path).cover);
      }
    } catch (_) {
      // An unreadable file has no cover. The row that shows it says so in
      // words elsewhere; the art tile just stays a note.
      bytes = null;
    }
    _pending.remove(path);
    _store(path, bytes);
    return bytes;
  }

  void _store(String path, Uint8List? bytes) {
    _done[path] = bytes;
    while (_done.length > maxEntries) {
      _done.remove(_done.keys.first);
    }
  }
}
