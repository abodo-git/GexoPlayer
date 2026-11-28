import 'dart:io';

/// Write [content] to [f] without ever leaving a half-written file: write a
/// sibling temp file, then rename over the target.
Future<void> writeAtomic(File f, String content) async {
  await f.parent.create(recursive: true);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  await tmp.rename(f.path);
}
