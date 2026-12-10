import 'dart:convert';

import 'package:path/path.dart' as p;

import 'text_decode.dart';
import 'track.dart';

/// M3U/M3U8 playlist import & export. Pure Dart, unit tested.
class GxM3u {
  /// Extended M3U with one #EXTINF line per track.
  static String encode(List<GxTrack> tracks) {
    final b = StringBuffer('#EXTM3U\n');
    for (final t in tracks) {
      b.writeln('#EXTINF:-1,${t.title}');
      b.writeln(t.path);
    }
    return b.toString();
  }

  /// Kept as a name on this class because the playlist importer has always
  /// called it here; the implementation lives in lib/core/text_decode.dart,
  /// shared with the lyrics reader, which meets the same files.
  static ({String text, bool utf8, bool cp1256}) decodeBytes(List<int> bytes) =>
      GxTextDecode.decodeBytes(bytes);
  static List<String> decode(String content, {String? baseDir}) {
    final out = <String>[];
    if (content.startsWith('\uFEFF')) content = content.substring(1);
    for (final raw in const LineSplitter().convert(content)) {
      var line = raw.trim();
      if (line.startsWith('file://')) {
        try {
          line = Uri.parse(line).toFilePath();
        } catch (_) {
          // error carries nothing: a file:// line that will not parse as a path
          // is not a path, and it is skipped by the same rule as a comment; the
          // exception names an offset in a string the caller cannot repair.
          continue;
        }
      }
      if (line.isEmpty || line.startsWith('#')) continue;
      final isRemote = line.contains('://');
      if (baseDir != null &&
          baseDir.isNotEmpty &&
          !isRemote &&
          !p.isAbsolute(line)) {
        out.add(p.normalize(p.join(baseDir, line)));
      } else {
        out.add(line);
      }
    }
    return out;
  }
}
