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
  static ({String text, bool utf8, bool cp1256}) decodeBytes(List<int> bytes) {
    try {
      return (text: utf8.decode(bytes), utf8: true, cp1256: false);
    } on FormatException {
      final latin = latin1.decode(bytes);
      final arabic = _cp1256(bytes);
      // Both readings are possible; they are told apart by what comes out, and
      // only the bytes above 0x7F can tell them apart - everything below is
      // identical in both. Under cp1256 a name written in cp1256 turns into
      // Arabic letters; under latin-1 the same bytes are accented Latin
      // punctuation. So: the reading is cp1256 when its high bytes are mostly
      // Arabic letters, and at least two of them, because one byte that cp1256
      // maps to a letter is how a single accented Latin name (0xE4 is "ä" in
      // latin-1 and "ن" in cp1256) would be misfiled.
      //
      // This is a measurement of the result, not a guess at the code page, and
      // it can still be wrong: a one-letter Arabic name reads as latin-1, and a
      // Latin name whose only accented byte is one cp1256 calls Arabic reads as
      // cp1256. The caller writes which reading was used, so a name that looks
      // wrong has an explanation somewhere.
      if (_looksCp1256(arabic, bytes)) {
        return (text: arabic, utf8: false, cp1256: true);
      }
      return (text: latin, utf8: false, cp1256: false);
    }
  }

  /// cp1256's upper half, from the standard codec's own table (generated, not
  /// typed: `bytes(range(0x80,0x100)).decode('cp1256')`), because Dart ships no
  /// cp1256 decoder and this is the code page an Arabic Windows writes.
  static const String _cp1256High =
      '\u{20AC}\u{067E}\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}\u{02C6}\u{2030}\u{0679}\u{2039}\u{0152}\u{0686}\u{0698}\u{0688}\u{06AF}\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{06A9}\u{2122}\u{0691}\u{203A}\u{0153}\u{200C}\u{200D}\u{06BA}\u{00A0}\u{060C}\u{00A2}\u{00A3}\u{00A4}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{06BE}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{00AF}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{00B9}\u{061B}\u{00BB}\u{00BC}\u{00BD}\u{00BE}\u{061F}\u{06C1}\u{0621}\u{0622}\u{0623}\u{0624}\u{0625}\u{0626}\u{0627}\u{0628}\u{0629}\u{062A}\u{062B}\u{062C}\u{062D}\u{062E}\u{062F}\u{0630}\u{0631}\u{0632}\u{0633}\u{0634}\u{0635}\u{0636}\u{00D7}\u{0637}\u{0638}\u{0639}\u{063A}\u{0640}\u{0641}\u{0642}\u{0643}\u{00E0}\u{0644}\u{00E2}\u{0645}\u{0646}\u{0647}\u{0648}\u{00E7}\u{00E8}\u{00E9}\u{00EA}\u{00EB}\u{0649}\u{064A}\u{00EE}\u{00EF}\u{064B}\u{064C}\u{064D}\u{064E}\u{00F4}\u{064F}\u{0650}\u{00F7}\u{0651}\u{00F9}\u{0652}\u{00FB}\u{00FC}\u{200E}\u{200F}\u{06D2}';

  static String _cp1256(List<int> bytes) {
    final b = StringBuffer();
    for (final byte in bytes) {
      if (byte < 0x80) {
        b.writeCharCode(byte);
      } else if (byte <= 0xFF) {
        b.write(_cp1256High[byte - 0x80]);
      } else {
        b.writeCharCode(byte);
      }
    }
    return b.toString();
  }

  /// Whether [cp1256Text] is the reading the bytes were written in.
  ///
  /// Only the bytes above 0x7F are counted, because the ones below are the same
  /// in every code page and counting them would let a long ASCII path outvote a
  /// short Arabic name.
  static bool _looksCp1256(String cp1256Text, List<int> bytes) {
    final high = bytes.where((b) => b >= 0x80).length;
    if (high == 0) return false;
    var arabic = 0;
    for (final r in cp1256Text.runes) {
      if ((r >= 0x0600 && r <= 0x06FF) ||
          (r >= 0xFB50 && r <= 0xFDFF) ||
          (r >= 0xFE70 && r <= 0xFEFF)) {
        arabic++;
      }
    }
    return arabic >= 2 && arabic * 2 >= high;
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
