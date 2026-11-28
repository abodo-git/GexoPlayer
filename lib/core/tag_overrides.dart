import 'dart:convert';
import 'dart:io';

import 'track.dart';

/// User edits to a track's tags. They are stored by Gexo Player and layered
/// over what the file says; the audio file itself is never modified.
class GxTagEdit {
  final String? title, artist, album, genre;
  final int? year, trackNumber;
  const GxTagEdit({
    this.title,
    this.artist,
    this.album,
    this.genre,
    this.year,
    this.trackNumber,
  });

  Map<String, dynamic> toJson() => {
    if (title != null) 'title': title,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    if (genre != null) 'genre': genre,
    if (year != null) 'year': year,
    if (trackNumber != null) 'track': trackNumber,
  };

  static GxTagEdit? fromJson(Object? j) {
    if (j is! Map) return null;
    String? s(Object? v) =>
        v is String && v.trim().isNotEmpty ? v.trim() : null;
    int? n(Object? v) => v is int && v > 0 ? v : null;
    final e = GxTagEdit(
      title: s(j['title']),
      artist: s(j['artist']),
      album: s(j['album']),
      genre: s(j['genre']),
      year: n(j['year']),
      trackNumber: n(j['track']),
    );
    return e.isEmpty ? null : e;
  }

  bool get isEmpty =>
      title == null &&
      artist == null &&
      album == null &&
      genre == null &&
      year == null &&
      trackNumber == null;
}

class GxTagOverrides {
  /// The app-wide set, used when tags are read and when library entries
  /// become tracks.
  static GxTagOverrides instance = GxTagOverrides();

  final Map<String, GxTagEdit> edits = {};

  GxTagEdit? of(String path) => edits[path];

  void set(String path, GxTagEdit e) {
    if (e.isEmpty) {
      edits.remove(path);
    } else {
      edits[path] = e;
    }
  }

  void clear(String path) => edits.remove(path);

  /// Layer the edit (if any) over the track's tags.
  void applyTo(GxTrack t) {
    final e = edits[t.path];
    if (e == null) return;
    if (e.title != null) t.title = e.title!;
    if (e.artist != null) t.artist = e.artist;
    if (e.album != null) t.album = e.album;
    if (e.genre != null) t.genre = e.genre;
    if (e.year != null) t.year = e.year;
    if (e.trackNumber != null) t.trackNumber = e.trackNumber;
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'edits': {for (final k in edits.keys) k: edits[k]!.toJson()},
  };

  static GxTagOverrides fromJson(Object? j) {
    final o = GxTagOverrides();
    if (j is Map && j['edits'] is Map) {
      (j['edits'] as Map).forEach((k, v) {
        final e = GxTagEdit.fromJson(v);
        if (k is String && e != null) o.edits[k] = e;
      });
    }
    return o;
  }

  static Future<GxTagOverrides> load(File f) async {
    try {
      if (!await f.exists()) return GxTagOverrides();
      return fromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return GxTagOverrides();
    }
  }

  Future<void> save(File f) async {
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()));
      await tmp.rename(f.path);
    } catch (_) {}
  }
}
