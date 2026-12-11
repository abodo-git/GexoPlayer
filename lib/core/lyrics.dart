import 'dart:async';
import 'dart:io';

import 'app_log.dart';
import 'id3_lyrics.dart';
import 'metadata.dart';
import 'text_decode.dart';

import 'package:path/path.dart' as p;

class GxLyricLine {
  final Duration time;
  final String text;
  const GxLyricLine(this.time, this.text);
}

/// Synced lyrics from an LRC file. Pure Dart.
class GxLyrics {
  final List<GxLyricLine> lines;
  final String? title, artist, album;
  final bool synced;
  const GxLyrics(
    this.lines, {
    this.title,
    this.artist,
    this.album,
    this.synced = true,
  });

  bool get isEmpty => lines.isEmpty;

  static final _stamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _tag = RegExp(r'^\[([a-zA-Z]+):(.*)\]\s*$');
  // Enhanced LRC carries a time for every word inside the line:
  // <00:12.34>word<00:12.60>word. This player shows a line at once and has no
  // use for word times, so the tags are removed from the text rather than shown
  // as markup in the lyrics band. Only a tag shaped like a time is touched, so
  // an ordinary "a < b" in a lyric survives.
  static final _wordStamp = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');

  /// Parse LRC text. Supports several timestamps per line, [offset:ms],
  /// metadata tags, CRLF, and BOM. Text without timestamps becomes plain
  /// (unsynced) lyrics.
  static GxLyrics parse(String raw) {
    final text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
    final out = <GxLyricLine>[];
    final plain = <String>[];
    String? ti, ar, al;
    var offset = 0;
    for (final lineRaw in text.split(RegExp(r'\r?\n'))) {
      final line = lineRaw.trimRight();
      if (line.isEmpty) continue;
      final stamps = _stamp.allMatches(line).toList();
      if (stamps.isEmpty) {
        final t = _tag.firstMatch(line);
        if (t != null) {
          final k = t.group(1)!.toLowerCase();
          final v = t.group(2)!.trim();
          if (k == 'ti') ti = v;
          if (k == 'ar') ar = v;
          if (k == 'al') al = v;
          if (k == 'offset') offset = int.tryParse(v) ?? 0;
          continue;
        }
        plain.add(line);
        continue;
      }
      final body =
          line.substring(stamps.last.end).replaceAll(_wordStamp, '').trim();
      for (final m in stamps) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final fracRaw = m.group(3);
        var ms = 0;
        if (fracRaw != null) {
          ms = int.parse(fracRaw.padRight(3, '0').substring(0, 3));
        }
        out.add(
          GxLyricLine(
            Duration(milliseconds: (min * 60 + sec) * 1000 + ms),
            body,
          ),
        );
      }
    }
    if (out.isEmpty) {
      return GxLyrics(
        [for (final l in plain) GxLyricLine(Duration.zero, l)],
        title: ti,
        artist: ar,
        album: al,
        synced: false,
      );
    }
    // Positive offset means lyrics appear earlier (LRC convention).
    //
    // The sort is by time and then by the line's place in the file, because
    // equal stamps are ordinary: two singers on one line, or an [offset:] that
    // pulls several lines onto 0:00. Dart's sort is not stable, so ordering by
    // time alone lets two lines written "a" then "b" come back "b" then "a" -
    // the listener reads the song's lines in the wrong order, and nothing about
    // the result says it happened.
    final indexed = [
      for (var i = 0; i < out.length; i++)
        (
          i,
          GxLyricLine(
            Duration(
              milliseconds: (out[i].time.inMilliseconds - offset).clamp(
                0,
                1 << 40,
              ),
            ),
            out[i].text,
          ),
        ),
    ]..sort((a, b) {
        final c = a.$2.time.compareTo(b.$2.time);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final shifted = [for (final e in indexed) e.$2];
    return GxLyrics(shifted, title: ti, artist: ar, album: al);
  }

  /// Index of the line being sung at [pos], or -1 before the first line.
  int indexAt(Duration pos) {
    if (!synced || lines.isEmpty) return -1;
    var lo = 0, hi = lines.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time <= pos) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// Find and parse `<track>.lrc` next to [audioPath]. Null when absent.
  ///
  /// A null here means "no lyrics to show", and the person sees the same empty
  /// band whether the file is missing or unreadable - which is the right thing
  /// on screen, since there is nothing they could do about a permissions error
  /// from inside the player. What is not right is losing the difference
  /// entirely: an .lrc that exists and cannot be read is a fact about the
  /// library, so it goes to the log with the path before the null.
  static Future<GxLyrics?> forTrack(String audioPath) async {
    var f = File(p.setExtension(audioPath, '.lrc'));
    if (!await f.exists()) {
      // Windows does not distinguish the case of a file name, so .lrc and .LRC
      // are one file there. Android and Linux do distinguish it, and lyric
      // files arrive with either spelling, so a track whose lyrics are in
      // song.LRC showed an empty band on those systems. One more stat is
      // cheap; listing the directory on every track change to catch .Lrc as
      // well would not be, and is not done.
      final upper = File(p.setExtension(audioPath, '.LRC'));
      if (await upper.exists()) f = upper;
    }
    try {
      if (await f.exists()) {
        // Read as bytes, not as a string: an .lrc has no declared encoding, and
        // the Windows tools that write one next to an album use the system code
        // page. A strict UTF-8 read of an Arabic .lrc throws, and the person saw
        // an empty lyrics band for a file full of lyrics. The same reader the
        // playlist importer uses decides between UTF-8, cp1256 and latin-1 by
        // what comes out, and says which one it used.
        final read = GxTextDecode.decodeBytes(await f.readAsBytes());
        if (!read.utf8) {
          // l10n-exempt: a code page name in a log line, never drawn on screen.
          unawaited(GxAppLog.write('LYRICS ${f.path} is not UTF-8, read as '
              '${read.cp1256 ? "cp1256" : "latin-1"}'));
        }
        final l = parse(read.text);
        if (!l.isEmpty) return l;
      }
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('LYRICS ${f.path} exists but could not be read, '
          'no lyrics shown: $e'));
    }
    // No .lrc worth showing: the file itself may carry lyrics in its tags,
    // which is how a library ripped in one pass usually has them. An .lrc wins
    // over the tag when both are there, because it is the one a person can
    // edit without touching the audio file.
    return await _fromTags(audioPath);
  }

  /// Lyrics carried in the audio file's own tags, parsed the same way.
  ///
  /// This costs one tag read on a track change, and only when there is no .lrc
  /// to show. The tags are read without the cover: the picture is the expensive
  /// part and nothing here uses it.
  static Future<GxLyrics?> _fromTags(String audioPath) async {
    if (!await File(audioPath).exists()) return null;
    try {
      final raw = GxMetadata.readSync(audioPath, cover: false).lyrics;
      if (raw != null && raw.trim().isNotEmpty) {
        final l = parse(raw);
        if (!l.isEmpty) return l;
      }
      // The tag reader has no lyrics path for mp3, and mp3 is most of a Windows
      // library, so the frames are read here when the file is an mp3: USLT, and
      // the TXXX frame ffmpeg writes for -metadata lyrics.
      if (p.extension(audioPath).toLowerCase() == '.mp3') {
        final uslt = await embeddedLyricsFromFile(File(audioPath));
        if (uslt != null) {
          final l = parse(uslt);
          if (!l.isEmpty) return l;
        }
      }
      return null;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('LYRICS embedded in $audioPath could not be '
          'read, no lyrics shown: $e'));
      return null;
    }
  }
}
