import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import 'app_log.dart';
import 'tag_overrides.dart';
import 'track.dart';

/// Plain tag data, safe to send between isolates.
class GxTags {
  final String? title, artist, album, genre;
  final int? trackNumber, year;
  final Duration? duration;

  /// Unsynchronised lyrics carried in the file's own tags, if any. Plain text,
  /// often with no timestamps at all - [GxLyrics.parse] decides whether it is
  /// synced.
  final String? lyrics;
  final Uint8List? cover;

  /// True when the file's tags could not be read at all: it is not the same
  /// answer as a file that simply carries none, and the scan says so.
  final bool unreadable;
  const GxTags({
    this.title,
    this.artist,
    this.album,
    this.genre,
    this.trackNumber,
    this.year,
    this.duration,
    this.cover,
    this.lyrics,
    this.unreadable = false,
  });
}

String? _clean(String? s) {
  final t = s?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

/// Reads tags and embedded cover art. Never throws: unreadable files give
/// an empty [GxTags] so the track keeps its file-name title.
class GxMetadata {
  static GxTags readSync(String path, {bool cover = true}) {
    try {
      final m = readMetadata(File(path), getImage: cover);
      Uint8List? art;
      if (cover && m.pictures.isNotEmpty) {
        final front = m.pictures.where(
          (x) => x.pictureType == PictureType.coverFront,
        );
        art = (front.isNotEmpty ? front.first : m.pictures.first).bytes;
      }
      return GxTags(
        title: _clean(m.title),
        artist: _clean(m.artist) ?? _clean(m.albumArtist),
        album: _clean(m.album),
        genre: m.genres.isEmpty ? null : _clean(m.genres.first),
        trackNumber: m.trackNumber,
        year: m.year?.year,
        duration: m.duration,
        cover: art,
        lyrics: _clean(m.lyrics),
      );
    } catch (e) {
      // write() is the log; it swallows its own failure. Inside Isolate.run the
      // log's path comes from a plugin channel a background isolate does not
      // have, so the line lands only for the reads on the main isolate - which
      // is the one the player takes when it loads a track.
      unawaited(GxAppLog.write('TAGS unreadable for "$path", the track shows '
          'its file name instead: $e'));
      return const GxTags(unreadable: true);
    }
  }

  static void apply(GxTrack t, GxTags g) {
    if (g.title != null) t.title = g.title!;
    t.artist = g.artist;
    t.album = g.album;
    t.genre = g.genre;
    t.trackNumber = g.trackNumber;
    t.year = g.year;
    t.duration = g.duration;
    t.cover = g.cover;
    GxTagOverrides.instance.applyTo(t);
    t.metaLoaded = true;
  }

  /// Load tags for [t] off the UI isolate.
  static Future<void> load(GxTrack t, {bool cover = true}) async {
    if (t.metaLoaded) return;
    final path = t.path;
    final tags = await Isolate.run(() => readSync(path, cover: cover));
    apply(t, tags);
  }
}
