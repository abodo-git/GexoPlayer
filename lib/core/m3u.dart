import 'dart:convert';

import 'package:path/path.dart' as p;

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

  /// The text of a playlist file, and whether it was valid UTF-8.
  ///
  /// A .m3u has no declared encoding - the format predates the question - and
  /// the players of the Windows era wrote the system code page. So a library
  /// with Arabic, Greek or Cyrillic names can produce a file that is not valid
  /// UTF-8, and a strict read throws: the person saw "could not read that
  /// playlist file" for a file that was perfectly fine, and nothing said the
  /// encoding was the problem.
  ///
  /// UTF-8 is tried first because it is what this app writes and what m3u8
  /// means. When the bytes are not UTF-8 they are read as latin-1, which cannot
  /// fail and keeps every ASCII byte exact, so the paths that are ASCII still
  /// work and the ones that are not come out wrong rather than vanishing. The
  /// caller is told which happened, so the wrongness can be said out loud.
  ///
  /// What this does not do: guess a code page. Without a library there is no
  /// way to tell cp1252 from cp1256 from cp1251 by looking, and a wrong guess
  /// would be worse than the honest fallback.
  static ({String text, bool utf8}) decodeBytes(List<int> bytes) {
    try {
      return (text: utf8.decode(bytes), utf8: true);
    } on FormatException {
      return (text: latin1.decode(bytes), utf8: false);
    }
  }

  /// Paths/URLs from [content]. Comment and header lines are skipped.
  /// Relative paths resolve against [baseDir] (the .m3u file's folder).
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
