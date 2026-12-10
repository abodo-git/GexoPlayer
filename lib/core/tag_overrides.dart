import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';
import 'strings.dart';
import 'track.dart';

/// User edits to a track's tags. They are stored by Gexo Player and layered
/// over what the file says; the audio file itself is never modified, which
/// test/comment_guarantees_test.dart checks byte for byte.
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

  /// True when there is a stored file that could not be read.
  ///
  /// A missing file means no edits, and that is empty. A file that exists and
  /// cannot be read means the person has edits this run cannot see, and
  /// reporting that as "no edits" would silently discard them - so it is a
  /// different answer, it is carried here, and a save refuses while it is set
  /// rather than writing over what could not be read.
  bool unreadable = false;
  String? readError;

  static Future<GxTagOverrides> load(File f) async {
    bool exists;
    try {
      exists = await f.exists();
    } catch (e) {
      return GxTagOverrides()
        ..unreadable = true
        ..readError = '$e';
    }
    if (!exists) return GxTagOverrides();
    try {
      return fromJson(jsonDecode(await f.readAsString()));
    } catch (e) {
      return GxTagOverrides()
        ..unreadable = true
        ..readError = '$e';
    }
  }

  /// Write the edits out. Returns null when they are on the disk, or what went
  /// wrong.
  ///
  /// Tried twice, because a transient failure is worth a second attempt, and
  /// then reported rather than swallowed: a save that fails silently closes
  /// the dialog, changes the title on screen, and loses the edit at the next
  /// start with nothing said. A retry on its own would only make the lie take
  /// longer.
  Future<String?> save(File f) async {
    if (unreadable) {
      return tr('the saved edits could not be read, so they were not overwritten');
    }
    String? err;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await writeAtomic(f, jsonEncode(toJson()));
        return null;
      } catch (e) {
        err = '$e';
      }
    }
    return err;
  }
}
