import 'dart:io';

/// Write [content] to [f] without ever leaving a half-written file: write a
/// sibling temp file, then rename over the target.
Future<void> writeAtomic(File f, String content) async {
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  await tmp.rename(f.path);
}

/// Move an unreadable file next to itself as `<name>.corrupt-<ms>` so a later
/// save cannot overwrite it. Returns the new path, or null if the move failed.
Future<String?> moveAside(File f) async {
  try {
    final dest = '${f.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}';
    await f.rename(dest);
    return dest;
  } catch (_) {
    return null;
  }
}
