import 'dart:convert';

import 'package:path/path.dart' as p;

import 'text_decode.dart';
import 'track.dart';

/// M3U/M3U8 playlist import & export. Pure Dart, unit tested.
class GxM3u {
  /// Extended M3U with one #EXTINF line per track, and how many could not be
  /// written.
  ///
  /// M3U has no escaping: a title or path with a line break in it would be read
  /// back as two entries, one of them a file nobody has. Those tracks are left
  /// out and counted, because a file that goes out short and says nothing is
  /// the import defect the other way round.
  static ({String text, int unwritable}) encodeReport(List<GxTrack> tracks) {
    final b = StringBuffer('#EXTM3U\n');
    var unwritable = 0;
    for (final t in tracks) {
      bool broken(String v) => v.contains('\n') || v.contains('\r');
      if (broken(t.path) || broken(t.title)) {
        unwritable++;
        continue;
      }
      b.writeln('#EXTINF:-1,${t.title}');
      b.writeln(t.path);
    }
    return (text: b.toString(), unwritable: unwritable);
  }

  /// The file's text only, for callers with nowhere to report the rest.
  static String encode(List<GxTrack> tracks) => encodeReport(tracks).text;

  /// Kept as a name on this class because the playlist importer has always
  /// called it here; the implementation lives in lib/core/text_decode.dart,
  /// shared with the lyrics reader, which meets the same files.
  static ({String text, bool utf8, bool cp1256}) decodeBytes(List<int> bytes) =>
      GxTextDecode.decodeBytes(bytes);
  /// The paths in [content], and how many lines could not be turned into one.
  ///
  /// A playlist that names ten files and yields seven is a fact about the file,
  /// not something to pass on silently: the importer's sentence says "imported
  /// 7", which reads as complete unless the other three are counted here.
  static ({List<String> paths, int unreadable}) decodeReport(
    String content, {
    String? baseDir,
  }) {
    final out = <String>[];
    var unreadable = 0;
    if (content.startsWith('\uFEFF')) content = content.substring(1);
    for (final raw in const LineSplitter().convert(content)) {
      var line = raw.trim();
      if (line.startsWith('file://')) {
        try {
          line = Uri.parse(line).toFilePath();
        } catch (_) {
          // The exception names an offset in a string the caller cannot
          // repair, so the error carries nothing - but the line itself does:
          // it is counted, and the importer says how many were lost.
          unreadable++;
          continue;
        }
        // On Windows a file URI with an authority is a share, and
        // `//host/share/x.mp3` is the UNC path for `\\host\share\x.mp3`. It
        // is normalized so it matches the separator the library stores. Only
        // that shape is touched: on POSIX this line never runs because
        // toFilePath() throws above, and a plain path is left exactly as it
        // was read.
        if (line.startsWith('//')) line = p.normalize(line);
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
    return (paths: out, unreadable: unreadable);
  }

  /// The paths only, for callers that have nowhere to report the rest.
  static List<String> decode(String content, {String? baseDir}) =>
      decodeReport(content, baseDir: baseDir).paths;
}
