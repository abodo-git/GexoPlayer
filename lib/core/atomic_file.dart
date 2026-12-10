import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_log.dart';

/// Write [content] to [f] without ever leaving a half-written file: write a
/// sibling temp file, then rename over the target.
Future<void> writeAtomic(File f, String content) async {
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  await tmp.rename(f.path);
}

/// How many `.corrupt-*` files are kept next to a store's file.
const int gxKeepAsides = 3;

/// Move an unreadable file next to itself as `<name>.corrupt-<us>` so a later
/// save cannot overwrite it. Keeps the newest [gxKeepAsides] and prunes the
/// rest, saying so in the log. Returns the new path, or null if it failed.
Future<String?> moveAside(File f) async {
  try {
    final dest = '${f.path}.corrupt-${DateTime.now().microsecondsSinceEpoch}';
    await f.rename(dest);
    await _pruneAsides(f);
    return dest;
  } catch (e) {
    // write() is the log; it swallows its own failure.
    unawaited(GxAppLog.write('ASIDE could not preserve "${f.path}", a later '
        'save may overwrite it: $e'));
    return null;
  }
}

Future<void> _pruneAsides(File f) async {
  try {
    final name = f.uri.pathSegments.last;
    final prefix = '$name.corrupt-';
    final asides = <MapEntry<int, File>>[];
    await for (final e in f.parent.list()) {
      if (e is! File) continue;
      final n = e.uri.pathSegments.last;
      if (!n.startsWith(prefix)) continue;
      final stamp = int.tryParse(n.substring(prefix.length));
      if (stamp != null) asides.add(MapEntry(stamp, e));
    }
    asides.sort((a, b) => b.key.compareTo(a.key));
    for (final old in asides.skip(gxKeepAsides)) {
      debugPrint('ASIDE pruned: ${old.value.path} (keeping $gxKeepAsides)');
      await old.value.delete();
    }
  } catch (e) {
    // Deliberately quiet, and this comment is the reason: the only thing this
    // catch loses is the pruning of old .corrupt- copies, so a failure leaves
    // MORE files on disk, never fewer. There is no state to lose and nothing a
    // reader could act on, so it stays a debug line on purpose.
    debugPrint('ASIDE prune skipped, old copies kept: $e');
  }
}
