import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'app_log.dart';
import 'atomic_file.dart';
import 'metadata.dart';
import 'saved_playlist.dart';
import 'tag_overrides.dart';
import 'track.dart';
import 'write_gate.dart';
import 'text_fold.dart';

const gxAudioExts = {
  '.mp3',
  '.flac',
  '.wav',
  '.ogg',
  '.oga',
  '.m4a',
  '.aac',
  '.opus',
  '.wma',
  '.aiff',
  '.aif',
  '.ape',
  '.mka',
  '.wv',
  '.mpc',
  '.tta',
};

/// One indexed file. Cover art is not stored (loaded on demand).
class GxEntry {
  final String path;
  int mtimeMs;
  int addedMs;

  /// The file behind this row was not there when something last looked - the
  /// engine failed to open it, or a scan found it gone. It is the same flag the
  /// queue and the up-next sheet draw, kept here so the library can answer
  /// "how many rows cannot play" without touching the disk while drawing.
  bool missing = false;

  GxEntry(
    this.path,
    String title, {
    String? artist,
    String? album,
    String? genre,
    int? trackNumber,
    int? year,
    int? durationMs,
    this.mtimeMs = 0,
    this.addedMs = 0,
  }) {
    _trackNumber = trackNumber;
    _year = year;
    _durationMs = durationMs;
    // Assigned here rather than in an initialising formal: the fields are
    // private, and a named parameter cannot be.
    _title = title;
    _artist = artist;
    _album = album;
    _genre = genre;
  }

  // These are the fields a computed grouping reads, and every one of them has
  // to appear in [groupingWriters] below. A field added here, read by a
  // grouping, and left out of that map is a cache bug this file cannot detect:
  // the grouping goes stale for that field and every test stays green, because
  // nothing can enumerate a class's fields at test time. Add the two in the
  // same edit.
  late String _title;
  String? _artist, _album, _genre;
  int? _trackNumber, _year, _durationMs;

  /// Called whenever a field the computed groupings read is written.
  ///
  /// The library that owns this entry sets it, so the grouping is invalidated
  /// by the write itself rather than by a caller remembering to announce it.
  /// That is the whole point: a cache keyed on one caller's idea of "changed"
  /// goes stale the moment another path writes an entry, and a stale grouping
  /// is a wrong album list, not a slow one.
  void Function()? _onChanged;

  /// Every field a computed grouping reads, with a way to write it.
  ///
  /// This is the one list. The cache tests drive themselves from it, so a field
  /// that is added to a grouping and left out of here is a field nothing
  /// asserts, and adding one means editing this map next to the setters that
  /// have to notify. It is the same rule as the entry map: one place, so there
  /// is nothing to remember twice.
  static final Map<String, void Function(GxEntry e, Object? v)> groupingWriters =
      {
        'title': (e, v) => e.title = v! as String,
        'artist': (e, v) => e.artist = v as String?,
        'album': (e, v) => e.album = v as String?,
        'genre': (e, v) => e.genre = v as String?,
        'trackNumber': (e, v) => e.trackNumber = v as int?,
        'year': (e, v) => e.year = v as int?,
        'durationMs': (e, v) => e.durationMs = v as int?,
      };

  void attachChanges(void Function() notify) => _onChanged = notify;

  void detachChanges() => _onChanged = null;

  int? get trackNumber => _trackNumber;
  set trackNumber(int? v) {
    _trackNumber = v;
    _onChanged?.call();
  }

  int? get year => _year;
  set year(int? v) {
    _year = v;
    _onChanged?.call();
  }

  int? get durationMs => _durationMs;
  set durationMs(int? v) {
    _durationMs = v;
    _onChanged?.call();
  }

  /// The fields a search reads. Each one clears [searchText] when it is set,
  /// so a tag edit refolds that entry and only that entry: the search used to
  /// refold every entry in the library on every keystroke.
  String get title => _title;
  set title(String v) {
    _title = v;
    searchText = null;
    _onChanged?.call();
  }

  String? get artist => _artist;
  set artist(String? v) {
    _artist = v;
    searchText = null;
    _onChanged?.call();
  }

  String? get album => _album;
  set album(String? v) {
    _album = v;
    searchText = null;
    _onChanged?.call();
  }

  String? get genre => _genre;
  set genre(String? v) {
    _genre = v;
    searchText = null;
    _onChanged?.call();
  }

  /// Title, artist, album and genre folded once, for the search to look in.
  /// Null means it has to be folded again - on the first search after the
  /// entry arrives, or after any of its four fields change.
  String? searchText;

  /// How many entries have been folded, over the life of the process. Read by
  /// the scale test, which asserts that a keystroke folds nothing.
  static int folds = 0;

  String get folded {
    final cached = searchText;
    if (cached != null) return cached;
    folds++;
    return searchText = foldForSearch(
      '$_title ${_artist ?? ''} ${_album ?? ''} ${_genre ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
    'path': path,
    'title': title,
    'artist': artist,
    'album': album,
    'genre': genre,
    'track': trackNumber,
    'year': year,
    'dur': durationMs,
    'mtime': mtimeMs,
    'added': addedMs,
    if (missing) 'miss': true,
  };

  static GxEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final path = j['path'];
    final title = j['title'];
    if (path is! String || title is! String) return null;
    String? s(Object? v) => v is String ? v : null;
    int? n(Object? v) => v is int ? v : null;
    return GxEntry(
      path,
      title,
      artist: s(j['artist']),
      album: s(j['album']),
      genre: s(j['genre']),
      trackNumber: n(j['track']),
      year: n(j['year']),
      durationMs: n(j['dur']),
      mtimeMs: n(j['mtime']) ?? 0,
      addedMs: n(j['added']) ?? 0,
    )..missing = j['miss'] == true;
  }

  GxTrack toTrack() {
    final t = GxTrack(path, title)
      ..artist = artist
      ..album = album
      ..genre = genre
      ..trackNumber = trackNumber
      ..year = year
      ..duration = durationMs == null
          ? null
          : Duration(milliseconds: durationMs!)
      ..metaLoaded = true;
    GxTagOverrides.instance.applyTo(t);
    return t;
  }
}

class GxAlbum {
  final String name;
  final String artist;
  final List<GxEntry> tracks;
  GxAlbum(this.name, this.artist, this.tracks);
  Duration get length =>
      Duration(milliseconds: tracks.fold(0, (a, t) => a + (t.durationMs ?? 0)));
}

class GxArtist {
  final String name;
  final List<GxEntry> tracks;
  GxArtist(this.name, this.tracks);
  int get albumCount => tracks.map((t) => t.album ?? '').toSet().length;
}

const unknownGenre = 'Unknown genre';

class GxGenre {
  final String name;
  final List<GxEntry> tracks;
  GxGenre(this.name, this.tracks);
}

class GxFolder {
  final String path;
  final List<GxEntry> tracks;
  GxFolder(this.path, this.tracks);

}

class GxScanResult {
  final int added, updated, removed, failed;

  /// Set when the folder exists but could not be listed (no permission, an
  /// I/O error). A folder that does not exist is not an error: it is empty. A failed listing is not an empty one: nothing was removed.
  final String? error;

  /// How many audio files the folder held, whether or not they were new. A scan
  /// that changes nothing and a folder with no music in it both report zero
  /// counts, and they are not the same answer.
  final int found;

  /// Files whose tags could not be read at all, as paths. A file that carries
  /// no tags is a different answer and is counted in [failed] instead.
  final List<String> unreadable;

  /// True when the folder itself was not there when the scan ran. Its entries
  /// are removed, which is the decision recorded for a missing root, but the
  /// summary has to say which of the two happened: "40 removed" reads as
  /// something the person did, and a folder that went away is not.
  final bool rootGone;

  const GxScanResult(
    this.added,
    this.updated,
    this.removed,
    this.failed, {
    this.error,
    this.rootGone = false,
    this.unreadable = const [],
    this.found = 0,
  });
}

/// Computed lists that need no saving of their own.
enum GxSmart { favorites, recentlyPlayed, mostPlayed, recentlyAdded }

/// The entry map, and the reason it is a type rather than a plain map.
///
/// Every write into it attaches the entry's change callback and raises the
/// library's revision, so there is no door left that puts an entry in or takes
/// one out without the groupings knowing. A plain `Map` would leave the
/// grouping cache depending on callers to announce their writes, which is the
/// shape that shows a renamed album under its old name: the write happened,
/// the cache never heard about it.
/// The form a path is compared in.
///
/// A Windows path is compared with forward slashes, so the same file written
/// either way is one row: a scan stores what the machine walked, and a
/// playlist, a drop or an argument can hand the other spelling. Everything
/// else is compared as it is, because a backslash is an ordinary character in
/// a POSIX file name and folding it would turn two different files into one.
final _driveShape = RegExp(r'^[A-Za-z]:[\\/]');

String libraryKey(String path) {
  final windowsShape = _driveShape.hasMatch(path) ||
      path.startsWith(r'\\') ||
      path.startsWith('//');
  return windowsShape ? path.replaceAll(r'\', '/') : path;
}

class _GxEntryMap extends MapBase<String, GxEntry> {
  _GxEntryMap(this._onChange);

  final Map<String, GxEntry> _inner = {};

  /// The key each row is stored under, by the form it is compared in. The rows
  /// keep the spelling they were stored with - a path is a path - and this is
  /// only how a lookup written the other way finds one.
  final Map<String, String> _byKey = {};
  final void Function() _onChange;

  @override
  GxEntry? operator [](Object? key) {
    final asked = '$key';
    final direct = _inner[asked];
    if (direct != null) return direct;
    final stored = _byKey[libraryKey(asked)];
    return stored == null ? null : _inner[stored];
  }

  /// The key the row for [path] is stored under, or [path] itself when there
  /// is no row. Callers that keep their own set keyed by path use this so the
  /// set agrees with the index.
  String storedKey(String path) => _byKey[libraryKey(path)] ?? path;

  @override
  void operator []=(String key, GxEntry value) {
    _inner[key] = value;
    _byKey[libraryKey(key)] = key;
    value.attachChanges(_onChange);
    _onChange();
  }

  @override
  GxEntry? remove(Object? key) {
    final asked = '$key';
    final stored = _inner.containsKey(asked)
        ? asked
        : _byKey[libraryKey(asked)];
    if (stored == null) return null;
    final e = _inner.remove(stored);
    _byKey.remove(libraryKey(stored));
    if (e == null) return null;
    e.detachChanges();
    _onChange();
    return e;
  }

  @override
  void clear() {
    for (final e in _inner.values) {
      e.detachChanges();
    }
    _inner.clear();
    _byKey.clear();
    _onChange();
  }

  @override
  Iterable<String> get keys => _inner.keys;

  @override
  int get length => _inner.length;

  @override
  bool get isEmpty => _inner.isEmpty;

  @override
  bool get isNotEmpty => _inner.isNotEmpty;

  @override
  bool containsKey(Object? key) => this[key] != null;
}

/// The media library: indexed tracks plus favorites, history and playlists.
/// Pure Dart (except [scan]); persisted as one JSON document.
class GxLibrary {
  static const unknownAlbum = 'Unknown album';
  static const unknownArtist = 'Unknown artist';
  static const variousArtists = 'Various artists';
  static const maxRecent = 50;

  late final Map<String, GxEntry> entries = _GxEntryMap(_changed);
  final Set<String> favorites = {};

  /// Play counts and last-played times (ms), keyed by path. They drive the
  /// smart lists, which are computed rather than stored.
  final Map<String, int> plays = {};
  final Map<String, int> lastPlayed = {};

  /// When a path was first indexed. Path-keyed like plays, so a file that
  /// leaves and returns keeps its place in Recently added.
  final Map<String, int> addedAt = {};
  final List<String> recent = [];
  final List<GxSavedPlaylist> playlists = [];
  final List<String> roots = [];

  int get length => entries.length;

  int _missingVersion = -1;
  int _missingCount = 0;

  /// How many of the rows cannot play.
  ///
  /// Cached against [_flagVersion], which every mark write bumps, so a header
  /// can ask on every frame without walking the index - and cannot be left
  /// showing a number from before the last mark.
  int get missingCount {
    if (_missingVersion == _flagVersion) return _missingCount;
    var n = 0;
    for (final e in entries.values) {
      if (e.missing) n++;
    }
    _missingCount = n;
    _missingVersion = _flagVersion;
    return n;
  }

  // --- Grouping ------------------------------------------------------------

  /// Bumped by every write that can change a grouping: a field written on an
  /// entry (through [GxEntry]'s own setters, whoever writes it), an entry put
  /// in, an entry taken out.
  ///
  /// It is not a counter a caller remembers to raise. The entry holds a
  /// callback that the library sets when it takes the entry, and the map sets
  /// it on the way in, so the write itself invalidates the grouping.
  int _rev = 0;

  /// How many times a grouping was actually computed. A count, not a clock:
  /// tests read it to tell a cache hit from a miss.
  int groupComputes = 0;

  void _changed() => _rev++;

  List<GxAlbum>? _albums;
  int _albumsRev = -1;
  List<GxArtist>? _artists;
  int _artistsRev = -1;
  List<GxGenre>? _genres;
  int _genresRev = -1;
  List<GxFolder>? _folders;
  int _foldersRev = -1;

  /// Tracks sharing an album name form one album (compilations included);
  /// untagged albums are split by artist so they do not merge into one blob.
  List<GxAlbum> albums() {
    if (_albums != null && _albumsRev == _rev) {
      return UnmodifiableListView(_albums!);
    }
    groupComputes++;
    final m = <String, List<GxEntry>>{};
    for (final e in entries.values) {
      final key = e.album == null
          ? '\u0000${(e.artist ?? unknownArtist).toLowerCase()}'
          : e.album!.toLowerCase();
      m.putIfAbsent(key, () => []).add(e);
    }
    final out = <GxAlbum>[];
    for (final l in m.values) {
      final artists = l.map((e) => (e.artist ?? unknownArtist)).toSet();
      out.add(
        GxAlbum(
          l.first.album ?? unknownAlbum,
          artists.length == 1 ? artists.first : variousArtists,
          _byTrack(l),
        ),
      );
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _albums = out;
    _albumsRev = _rev;
    return UnmodifiableListView(out);
  }

  List<GxArtist> artists() {
    if (_artists != null && _artistsRev == _rev) {
      return UnmodifiableListView(_artists!);
    }
    groupComputes++;
    final m = <String, List<GxEntry>>{};
    final names = <String, String>{};
    for (final e in entries.values) {
      final n = e.artist ?? unknownArtist;
      m.putIfAbsent(n.toLowerCase(), () => []).add(e);
      names.putIfAbsent(n.toLowerCase(), () => n);
    }
    final out = [for (final k in m.keys) GxArtist(names[k]!, _byTrack(m[k]!))];
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _artists = out;
    _artistsRev = _rev;
    return UnmodifiableListView(out);
  }

  /// Tracks grouped by genre tag (case-insensitive). Untagged files are
  /// listed under [unknownGenre]. Biggest genres first.
  /// Layer a user tag edit over the indexed entry so albums, artists and
  /// genres regroup. [e] null means the edit was removed (the next scan
  /// restores the file's own tags).
  void applyEdit(String path, GxTagEdit? e) {
    final en = entries[path];
    if (en == null || e == null) return;
    if (e.title != null) en.title = e.title!;
    if (e.artist != null) en.artist = e.artist;
    if (e.album != null) en.album = e.album;
    if (e.genre != null) en.genre = e.genre;
    if (e.year != null) en.year = e.year;
    if (e.trackNumber != null) en.trackNumber = e.trackNumber;
  }

  List<GxGenre> genres() {
    if (_genres != null && _genresRev == _rev) {
      return UnmodifiableListView(_genres!);
    }
    groupComputes++;
    final m = <String, List<GxEntry>>{};
    final names = <String, String>{};
    for (final e in entries.values) {
      final g = (e.genre == null || e.genre!.trim().isEmpty)
          ? unknownGenre
          : e.genre!.trim();
      m.putIfAbsent(g.toLowerCase(), () => []).add(e);
      names.putIfAbsent(g.toLowerCase(), () => g);
    }
    final out = [for (final k in m.keys) GxGenre(names[k]!, _byTrack(m[k]!))];
    out.sort((a, b) {
      final c = b.tracks.length.compareTo(a.tracks.length);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _genres = out;
    _genresRev = _rev;
    return UnmodifiableListView(out);
  }

  List<GxFolder> folders() {
    if (_folders != null && _foldersRev == _rev) {
      return UnmodifiableListView(_folders!);
    }
    groupComputes++;
    final m = <String, List<GxEntry>>{};
    for (final e in entries.values) {
      m.putIfAbsent(p.dirname(e.path), () => []).add(e);
    }
    final out = [for (final k in m.keys) GxFolder(k, _byTrack(m[k]!))];
    out.sort((a, b) => a.path.compareTo(b.path));
    _folders = out;
    _foldersRev = _rev;
    return UnmodifiableListView(out);
  }

  static List<GxEntry> _byTrack(List<GxEntry> l) {
    final c = [...l];
    c.sort((a, b) {
      final t = (a.trackNumber ?? 9999).compareTo(b.trackNumber ?? 9999);
      return t != 0
          ? t
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return c;
  }

  List<GxEntry> favoriteEntries() => [
    for (final f in favorites)
      if (entries[f] != null) entries[f]!,
  ];

  List<GxEntry> recentEntries() => [
    for (final r in recent)
      if (entries[r] != null) entries[r]!,
  ];

  /// Fold every entry's search text now, so the first search does not pay for
  /// it.
  ///
  /// The fold is lazy and one-time, and at fifty thousand tracks it costs about
  /// 116 ms - measured by test/scale_probe_test.dart. That cost used to land on
  /// the person's first keystroke; done here, on an idle turn after the library
  /// loads, the first search costs what every later one costs, about 9 ms at the
  /// same size. Nothing else changes: the fold is a cache, and a warm one
  /// produces the same answers.
  void warmSearch() {
    for (final e in entries.values) {
      e.folded;
    }
  }

  List<GxEntry> search(String query) {
    final q = foldForSearch(query.trim());
    if (q.isEmpty) return entries.values.toList();
    return entries.values.where((e) => e.folded.contains(q)).toList();
  }

  // --- Favorites, history, playlists ----------------------------------------

  /// Forget entries: the library stops knowing these paths.
  ///
  /// Playlists that name them keep their rows and show them as missing, which
  /// is a state the rows already handle. Returns everything needed to put them
  /// back, so the undo is a restore and not a rebuild.
  GxForgotten forgetEntries(Iterable<String> paths) {
    final f = GxForgotten();
    for (final path in paths) {
      final e = entries.remove(path);
      if (e == null) continue;
      f.entries.add(e);
      if (favorites.remove(path)) f.favorites.add(path);
      if (recent.remove(path)) f.recent.insert(0, path);
      final p = plays.remove(path);
      if (p != null) f.plays[path] = p;
      final l = lastPlayed.remove(path);
      if (l != null) f.lastPlayed[path] = l;
    }
    return f;
  }

  /// Put back exactly what [forgetEntries] took.
  void restoreEntries(GxForgotten f) {
    for (final e in f.entries) {
      entries[e.path] = e;
    }
    favorites.addAll(f.favorites);
    for (final path in f.recent.reversed) {
      if (recent.contains(path)) continue;
      recent.insert(0, path);
    }
    plays.addAll(f.plays);
    lastPlayed.addAll(f.lastPlayed);
  }

  bool toggleFavorite(String path) {
    // Recorded against the key the row is stored under, so a favourite added
    // through the other spelling is still that row's favourite.
    final key = entries is _GxEntryMap
        ? (entries as _GxEntryMap).storedKey(path)
        : path;
    if (!favorites.remove(key)) {
      favorites.add(key);
      return true;
    }
    return false;
  }

  /// Record a length the app has read from the file itself.
  ///
  /// The index is the only thing that knows a file's length without opening it,
  /// and it was only ever filled by a scan. A track whose tags were read at
  /// playback time knew its own length and told nobody, so every reader of the
  /// index - the playlist editor's total, the album lengths - disagreed with
  /// the player about the same file. Returns true when something changed, so a
  /// caller can decide whether to save.
  bool noteDuration(String path, int? ms) {
    if (ms == null || ms <= 0) return false;
    final e = entries[path];
    if (e == null) return false;
    if (e.durationMs == ms) return false;
    e.durationMs = ms;
    return true;
  }

  void played(String path) {
    recent.remove(path);
    recent.insert(0, path);
    if (recent.length > maxRecent) recent.removeRange(maxRecent, recent.length);
    plays[path] = (plays[path] ?? 0) + 1;
    lastPlayed[path] = DateTime.now().millisecondsSinceEpoch;
  }

  /// One revision value that changes whenever a smart list's contents would
  /// change.
  ///
  /// It is read off the data rather than bumped by writers: a writer that
  /// forgot to bump would hand back a stale list, and the list of writers is
  /// exactly what drifts. It covers membership (how many entries, favourites
  /// and recent rows there are, and which row is newest) and the play totals.
  /// It does not cover a rename: retitling a track can leave the alphabetical
  /// tiebreak order stale until the next play, scan or favourite change. That
  /// is a sort order, never a wrong set of tracks, and it is the price of a
  /// key that costs nothing to compute over forty thousand rows.
  int _smartRevision() {
    var playsTotal = 0;
    for (final v in plays.values) {
      playsTotal += v;
    }
    return Object.hash(
      entries.length,
      favorites.length,
      recent.length,
      recent.isEmpty ? '' : recent.first,
      playsTotal,
    );
  }

  final Map<GxSmart, (int, List<GxEntry>)> _smartCache = {};

  /// Entries for a smart list, in its natural order.
  ///
  /// Computed once per revision and reused: sorting forty thousand entries
  /// costs more than a frame, and the list is asked for on every build of the
  /// page that shows it. The result is read-only for the same reason
  /// [GxPlaylist.paths] is - a caller that edited it would be editing the
  /// cache.
  List<GxEntry> smart(GxSmart kind) {
    final rev = _smartRevision();
    final hit = _smartCache[kind];
    if (hit != null && hit.$1 == rev) return hit.$2;
    final out = UnmodifiableListView(_computeSmart(kind));
    _smartCache[kind] = (rev, out);
    return out;
  }

  List<GxEntry> _computeSmart(GxSmart kind) {
    switch (kind) {
      case GxSmart.favorites:
        final out = [
          for (final p in favorites)
            if (entries[p] != null) entries[p]!,
        ];
        out.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        return out;
      case GxSmart.recentlyPlayed:
        return [
          for (final p in recent)
            if (entries[p] != null) entries[p]!,
        ];
      case GxSmart.mostPlayed:
        final out = [
          for (final e in entries.values)
            if ((plays[e.path] ?? 0) > 0) e,
        ];
        out.sort((a, b) {
          final c = (plays[b.path] ?? 0).compareTo(plays[a.path] ?? 0);
          return c != 0
              ? c
              : a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
        return out;
      case GxSmart.recentlyAdded:
        final out = List<GxEntry>.of(entries.values);
        out.sort((a, b) => b.addedMs.compareTo(a.addedMs));
        return out;
    }
  }

  /// Save [paths] as playlist [name] (replaces an existing one).
  /// Returns the playlist, or null when the name is empty.
  GxSavedPlaylist? savePlaylist(String name, Iterable<String> paths) {
    final n = name.trim();
    if (n.isEmpty) return null;
    final existing = playlistNamed(n);
    if (existing != null) {
      setPlaylistTracks(existing.id, paths);
      return existing;
    }
    return createPlaylist(n, paths: paths);
  }

  // --- Named playlists ------------------------------------------------------

  int _seq = 0;
  int _now() => DateTime.now().millisecondsSinceEpoch;
  String _newId() => 'p${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  GxSavedPlaylist? playlistById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Case-insensitive name lookup, so "Gym" and "gym" are one playlist.
  GxSavedPlaylist? playlistNamed(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final p in playlists) {
      if (p.name.toLowerCase() == n) return p;
    }
    return null;
  }

  bool playlistNameTaken(String name, {String? exceptId}) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return false;
    for (final p in playlists) {
      if (p.id != exceptId && p.name.toLowerCase() == n) return true;
    }
    return false;
  }

  /// Create a playlist. Returns null when the name is empty or already used.
  GxSavedPlaylist? createPlaylist(
    String name, {
    Iterable<String>? paths,
    String? id,
  }) {
    final n = name.trim();
    if (n.isEmpty || playlistNameTaken(n)) return null;
    final now = _now();
    final p = GxSavedPlaylist(
      id: id ?? _newId(),
      name: n,
      paths: paths?.toList() ?? <String>[],
      created: now,
      updated: now,
    );
    playlists.add(p);
    return p;
  }

  bool renamePlaylist(String id, String name) {
    final n = name.trim();
    final p = playlistById(id);
    if (p == null || n.isEmpty || playlistNameTaken(n, exceptId: id)) {
      return false;
    }
    p.name = n;
    p.updated = _now();
    return true;
  }

  /// Put a deleted playlist back (undo). No-op if the id already exists.
  bool restorePlaylist(GxSavedPlaylist p) {
    if (playlistById(p.id) != null) return false;
    playlists.add(p);
    return true;
  }

  bool deletePlaylist(String id) {
    final i = playlists.indexWhere((p) => p.id == id);
    if (i < 0) return false;
    playlists.removeAt(i);
    return true;
  }

  /// Copy a playlist under a free name ("Mix copy", "Mix copy 2", ...).
  GxSavedPlaylist? duplicatePlaylist(String id) {
    final src = playlistById(id);
    if (src == null) return null;
    var name = '${src.name} copy';
    var n = 2;
    while (playlistNameTaken(name)) {
      name = '${src.name} copy $n';
      n++;
    }
    return createPlaylist(name, paths: src.paths);
  }

  /// Append the paths that are not already there. Returns how many were added.
  int addToPlaylist(String id, Iterable<String> paths) {
    final p = playlistById(id);
    if (p == null) return 0;
    var n = 0;
    for (final path in paths) {
      if (!p.paths.contains(path)) {
        p.addPath(path);
        n++;
      }
    }
    if (n > 0) p.updated = _now();
    return n;
  }

  /// Replace the tracks of a playlist, keeping its identity and name.
  bool setPlaylistTracks(String id, Iterable<String> paths) {
    final p = playlistById(id);
    if (p == null) return false;
    // Copy first: callers pass the playlist's own list when reordering.
    p.setPaths(paths);
    p.updated = _now();
    return true;
  }

  /// Paths in [p] that are not on disk. [exists] is injectable for tests.
  List<String> missingIn(GxSavedPlaylist p, {bool Function(String)? exists}) {
    // The index, not the disk. A count computed by stat-ing every file on
    // every render measures the machine while drawing a row: it stalls on a
    // real library, and it reports on something other than the library - a
    // file that is on disk but not indexed is not playable from here. A path
    // the index does not have, or has flagged, is missing; the scan is what
    // corrects the index when the disk and the index disagree.
    final check =
        exists ??
        (path) {
          final e = entries[path];
          return e != null && !e.missing;
        };
    return [
      for (final path in p.paths)
        if (!check(path)) path,
    ];
  }

  /// How many rows of [p] the library cannot play, without building the list.
  ///
  /// The surfaces that show this number ask for it on every build, once per
  /// playlist row, so it counts instead of allocating a list per frame.
  int missingCountIn(GxSavedPlaylist p) {
    // Measured, not guessed: on a forty-thousand row playlist the uncached
    // count is about 1.2ms, so sixty rows of it would be a 79ms frame. The
    // number is cached against the two things that can change it - the flags
    // (this counter, bumped by noteMissing and by a scan) and the playlist's
    // own length - because it is asked for once per row on every build.
    final hit = _missCache[p.id];
    if (hit != null && hit.$1 == _flagVersion && hit.$2 == p.rev) {
      return hit.$3;
    }
    var n = 0;
    for (final path in p.paths) {
      final e = entries[path];
      if (e == null || e.missing) n++;
    }
    _missCache[p.id] = (_flagVersion, p.rev, n);
    return n;
  }

  /// Bumped by everything that can change which rows cannot play. A cache is
  /// invalidated by the write itself, not by the caller remembering to.
  int _flagVersion = 0;
  final Map<String, (int, int, int)> _missCache = {};

  /// How long an answer about a folder stays good.
  ///
  /// Short on purpose. The answer is about the disk, and the disk changes
  /// without the library changing: a drive is unplugged, or plugged back in. A
  /// cache keyed on the library's revision would keep a folder saying
  /// "(folder missing)" for as long as nothing else touched the library, which
  /// is a measurement outliving the thing it measured. Half a second is long
  /// enough that scrolling does not stat the same folder on every frame, and
  /// short enough that the row a person is looking at can change its mind while
  /// they watch it.
  static const folderCheckLifetime = Duration(milliseconds: 500);

  /// Whether the folder behind [path] is on disk.
  ///
  /// Asked from the row that leads to the folder, not from the list: a library
  /// of two thousand folders cost 63 ms to check in one go, measured, which is a
  /// hitch on the frame that opens the tab and seconds on a network path. One
  /// row, one check, and the answer kept for [folderCheckLifetime]. [exists] and
  /// [now] are for tests and for a caller that already knows the answer.
  bool folderOnDisk(
    String path, {
    bool Function(String path)? exists,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final hit = _folderOnDisk[path];
    if (hit != null && clock.difference(hit.$1) < folderCheckLifetime) {
      return hit.$2;
    }
    final there = (exists ?? (String p) => Directory(p).existsSync())(path);
    _folderOnDisk[path] = (clock, there);
    return there;
  }

  final Map<String, (DateTime, bool)> _folderOnDisk = {};

  /// Whether the index says this path is on disk right now.
  ///
  /// One place, because it is the predicate the queue adopts after a scan: a
  /// path the index has no entry for has not been found, and an entry that is
  /// still marked has not been found either. Written as one method so an
  /// optimistic caller cannot clear a real mark by asking a different question -
  /// the scan's answer is only ever "found" for a path the index holds and does
  /// not have marked.
  bool isPresent(String path) {
    final e = entries[path];
    return e != null && !e.missing;
  }

  /// Record that a path's file is not there, or that it is back. Called by the
  /// engine's side of the app when playback discovers the truth; a scan sets it
  /// the other way by re-indexing the file.
  void noteMissing(String path, {bool missing = true}) {
    final e = entries[path];
    if (e == null || e.missing == missing) return;
    e.missing = missing;
    _flagVersion++;
  }

  /// Drop the paths that are no longer on disk. Returns how many went.
  int removeMissingFrom(String id, {bool Function(String)? exists}) {
    final p = playlistById(id);
    if (p == null) return 0;
    final gone = missingIn(p, exists: exists).toSet();
    if (gone.isEmpty) return 0;
    p.removeWhere(gone.contains);
    p.updated = _now();
    return gone.length;
  }

  /// Paths that appear more than once, counting the extra copies.
  int duplicateCount(GxSavedPlaylist p) {
    final seen = <String>{};
    var dupes = 0;
    for (final path in p.paths) {
      if (!seen.add(path)) dupes++;
    }
    return dupes;
  }

  /// Keep the first copy of each path. Returns how many were dropped.
  int dedupePlaylist(String id) {
    final p = playlistById(id);
    if (p == null) return 0;
    final seen = <String>{};
    final keep = <String>[];
    for (final path in p.paths) {
      if (seen.add(path)) keep.add(path);
    }
    final dropped = p.paths.length - keep.length;
    if (dropped == 0) return 0;
    p.setPaths(keep);
    p.updated = _now();
    return dropped;
  }

  /// Playlists ordered by name, for menus and the library tab.
  List<GxSavedPlaylist> playlistsByName() {
    final out = List<GxSavedPlaylist>.of(playlists);
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  // --- Scan ------------------------------------------------------------------

  /// Index every audio file under [dir]. Unchanged files (same mtime) are
  /// skipped; entries for files that vanished from [dir] are removed.
  /// [onProgress] gets (done, total).
  /// Index what is in [dir].
  ///
  /// [listed] is the listing, when the caller already has it - the folder source
  /// walks the folder once and answers both "which folder" and "what is in it",
  /// and a scan that walked it again would be the second half of an operation
  /// no test could fake. Left out, the folder is walked here.
  Future<GxScanResult> scan(
    Directory dir, {
    void Function(int done, int total)? onProgress,
    List<String>? listed,
    String? listedError,
  }) async {
    final root = p.normalize(dir.path);
    // What the walk could not read, if the caller did the walking. A partial
    // listing is a result: index what it holds, and decide nothing about the
    // rest.
    String? error = listedError;
    // Read once, before the listing: the answer is what the summary says.
    //
    // Asked whoever did the listing. The report names this folder, so the
    // answer about it cannot depend on which half of the operation ran: a
    // folder that went away between the walk and the scan must still be
    // reported as gone, not as "N removed" with no reason.
    final rootGone = !dir.existsSync();
    // A root that does not exist means its tracks are gone: that is a
    // successful, empty listing, and its entries go (the marks and addedAt are
    // path-keyed and come back with them). A root that exists but cannot be
    // listed is unknown, so nothing is touched.
    final files = <File>[
      if (!rootGone) for (final f in listed ?? const <String>[]) File(f),
    ];
    if (listed == null && !rootGone) {
      await for (final e
          in dir
              .list(recursive: true, followLinks: false)
              .handleError((Object x) => error ??= '$x')) {
        if (e is File &&
            gxAudioExts.contains(p.extension(e.path).toLowerCase())) {
          files.add(e);
        }
      }
    }
    // A listing that found nothing and failed says nothing about the folder:
    // keep every entry, remove nothing, and say so. A listing that failed but
    // still holds files is a half-read folder - those files are indexed, and
    // the removal below is skipped because an incomplete listing cannot say
    // what is gone.
    if (error != null && files.isEmpty) {
      return GxScanResult(0, 0, 0, 0, error: error);
    }
    if (!roots.contains(root)) roots.add(root);
    final seen = <String>{};
    var added = 0, updated = 0, failed = 0, done = 0;
    final unreadable = <String>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    // Read tags in small batches inside one isolate per batch.
    const batch = 16;
    for (var i = 0; i < files.length; i += batch) {
      final chunk = files.sublist(i, (i + batch).clamp(0, files.length));
      final todo = <String, int>{};
      for (final f in chunk) {
        seen.add(f.path);
        final mtime = f.statSync().modified.millisecondsSinceEpoch;
        final old = entries[f.path];
        if (old != null && old.mtimeMs == mtime) continue;
        todo[f.path] = mtime;
      }
      if (todo.isNotEmpty) {
        final paths = todo.keys.toList();
        final tags = await Isolate.run(
          () => [
            for (final path in paths) GxMetadata.readSync(path, cover: false),
          ],
        );
        for (var k = 0; k < paths.length; k++) {
          final path = paths[k];
          final g = tags[k];
          final old = entries[path];
          if (g.unreadable) unreadable.add(path);
          if (g.title == null && g.artist == null && g.duration == null) {
            failed++;
          }
          final e = GxEntry(
            path,
            g.title ?? p.basenameWithoutExtension(path),
            artist: g.artist,
            album: g.album,
            genre: g.genre,
            trackNumber: g.trackNumber,
            year: g.year,
            durationMs: g.duration?.inMilliseconds,
            mtimeMs: todo[path]!,
            addedMs: old?.addedMs ?? addedAt[path] ?? now,
          );
          // Re-indexed means the file is on disk right now, so whatever the
          // engine said about it before is no longer true.
          entries[path] = e..missing = false;
          addedAt[path] = e.addedMs;
          old == null ? added++ : updated++;
        }
      }
      done += chunk.length;
      onProgress?.call(done, files.length);
    }
    final prefix = root.endsWith(p.separator) ? root : root + p.separator;
    final gone = error != null
        ? const <String>[]
        : entries.keys
            .where((k) => k.startsWith(prefix) && !seen.contains(k))
            .toList();
    for (final k in gone) {
      entries.remove(k);
    }
    // The scan is the other writer of the flags (it re-indexes a file that came
    // back and drops the entry of one that went), so it invalidates the count
    // it just changed.
    _flagVersion++;
    return GxScanResult(
      added,
      updated,
      gone.length,
      failed,
      rootGone: rootGone,
      unreadable: unreadable,
      found: files.length,
      // Carried out with the counts: a half-read folder reports both what it
      // indexed and what it could not read, so the sentence cannot deny either.
      error: error,
    );
  }

  // --- JSON ------------------------------------------------------------------

  Map<String, dynamic> toJson() => {
    'version': 3,
    'roots': roots,
    'entries': [for (final e in entries.values) e.toJson()],
    'favorites': favorites.toList(),
    'recent': recent,
    'playlists': [for (final p in playlists) p.toJson()],
    'plays': plays,
    'lastPlayed': lastPlayed,
    'addedAt': addedAt,
  };

  static GxLibrary fromJson(Map<String, dynamic> j) {
    final l = GxLibrary();
    if (j['roots'] is List) {
      l.roots.addAll((j['roots'] as List).whereType<String>());
    }
    if (j['entries'] is List) {
      for (final x in j['entries'] as List) {
        final e = GxEntry.fromJson(x);
        if (e != null) l.entries[e.path] = e;
      }
    }
    if (j['favorites'] is List) {
      l.favorites.addAll((j['favorites'] as List).whereType<String>());
    }
    if (j['recent'] is List) {
      l.recent.addAll(
        (j['recent'] as List).whereType<String>().take(maxRecent),
      );
    }
    final pls = j['plays'];
    if (pls is Map) {
      pls.forEach((k, v) {
        if (k is String && v is int && v > 0) l.plays[k] = v;
      });
    }
    final lp = j['lastPlayed'];
    if (lp is Map) {
      lp.forEach((k, v) {
        if (k is String && v is int && v > 0) l.lastPlayed[k] = v;
      });
    }
    final aa = j['addedAt'];
    if (aa is Map) {
      aa.forEach((k, v) {
        if (k is String && v is int && v > 0) l.addedAt[k] = v;
      });
    }
    // Libraries saved before addedAt existed: seed it from the entries.
    for (final e in l.entries.values) {
      if (e.addedMs > 0) l.addedAt.putIfAbsent(e.path, () => e.addedMs);
    }
    final pl = j['playlists'];
    if (pl is List) {
      for (final x in pl) {
        final p = GxSavedPlaylist.fromJson(x);
        if (p != null && l.playlistById(p.id) == null) l.playlists.add(p);
      }
    } else if (pl is Map) {
      // Version 1 stored a plain name -> paths map: give each one an id.
      var i = 0;
      pl.forEach((k, v) {
        if (k is String && v is List) {
          final p = GxSavedPlaylist.fromJson({
            'name': k,
            'paths': v.whereType<String>().toList(),
          }, fallbackId: 'legacy${i++}');
          if (p != null && !l.playlistNameTaken(p.name)) l.playlists.add(p);
        }
      });
    }
    return l;
  }
}

/// Loads and saves the library JSON. Best effort, never throws - held by
/// test/comment_guarantees_test.dart.
/// What a library write did. See [GxLibraryStore.save].
enum GxSaveResult {
  /// The bytes reached the disk.
  saved,

  /// A write was attempted and did not land. The person has to be told.
  failed,

  /// The write gate is holding, so nothing was attempted. Not a failure, and
  /// not something to show: routine during a load, a problem only if it stays.
  refused,
}

class GxLibraryStore with GxWriteGate {
  final Future<File> Function() _target;
  GxLibraryStore(this._target);

  /// Why the last load fell back to an empty library, or null if it did not.
  /// A file that exists but cannot be read is moved aside (never overwritten),
  /// so the next save cannot destroy what might still be recoverable.
  String? loadError;

  /// Where an unreadable file was moved, if it was.
  String? asidePath;

  Future<GxLibrary> load() async {
    hold('loading');
    loadError = null;
    asidePath = null;
    try {
      final f = await _target();
      if (!await f.exists()) return GxLibrary();
      try {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map<String, dynamic>) return GxLibrary.fromJson(raw);
        loadError = 'not a library file';
      } catch (e) {
        loadError = '$e';
      }
      asidePath = await moveAside(f);
    } catch (e) {
      loadError ??= '$e';
    } finally {
      release('loading');
    }
    return GxLibrary();
  }

  /// Write this session's library beside the live file. Used only when the
  /// live file could not be loaded: the saved bytes stay exactly as they are,
  /// and the session's edits are still somewhere he can be pointed at.
  Future<void> saveRecovery(GxLibrary l) async {
    try {
      final f = await _target();
      final dest = File('${f.path}.recovery');
      await writeAtomic(dest, jsonEncode(l.toJson()));
      // write() is the log; it swallows its own failure. A debugPrint went to
      // nowhere in a shipped build, and this write only happens when the live
      // library could not be read: the session holds the only copy of the
      // playlists and tag edits.
      unawaited(GxAppLog.write('RECOVERY library written: ${dest.path}'));
    } catch (e) {
      // The live library could not be read and the recovery copy could not be
      // written: this session's playlist and tag edits exist only in memory.
      unawaited(GxAppLog.write(
          'RECOVERY library not written, edits are memory only: $e'));
    }
  }

  /// Writes the library and says which of three things happened.
  ///
  /// This used to swallow every failure. A library that fails to write is not
  /// recoverable next launch the way the state file is: playlists, tags and
  /// ratings would revert with nothing said, which is the tag-save defect one
  /// layer down.
  ///
  /// The three answers are kept apart on purpose. [GxSaveResult.saved] is the
  /// write landing. [GxSaveResult.failed] is a write that was attempted and did
  /// not land - the one the person has to be told about. [GxSaveResult.refused]
  /// is a write the gate would not let through, so nothing was attempted:
  /// routine during a load, a real problem if it persists, and in neither case
  /// something to put on screen.
  Future<GxSaveResult> save(GxLibrary l) async {
    if (!admitWrite('library')) return GxSaveResult.refused;
    try {
      final f = await _target();
      await writeAtomic(f, jsonEncode(l.toJson()));
      return GxSaveResult.saved;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('LIBRARY save failed, the file on disk is the '
          'last one that landed: $e'));
      return GxSaveResult.failed;
    }
  }
}

/// What [GxLibrary.forgetEntries] took, so it can be put back exactly.
class GxForgotten {
  final List<GxEntry> entries = [];
  final Set<String> favorites = {};
  final List<String> recent = [];
  final Map<String, int> plays = {};
  final Map<String, int> lastPlayed = {};
  bool get isEmpty => entries.isEmpty;
}
