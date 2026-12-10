import 'dart:collection';
/// A named, ordered list of track paths stored in the library.
///
/// Playlists keep paths rather than track objects so they survive a rescan and
/// can hold files that are not indexed yet; the UI resolves each path against
/// the library and marks the ones it cannot find as missing.

class GxSavedPlaylist {
  /// Stable identity: survives a rename, so the player can stay attached to
  /// the playlist it is playing.
  final String id;
  String name;

  final List<String> _paths;

  /// Bumped by every change to the rows.
  ///
  /// Anything that caches a fact about this playlist's contents keys on this,
  /// and the mutators below are the only way in - so a feature written later
  /// cannot invalidate the cache by forgetting to. A list of known mutators
  /// maintained beside the data drifts; this one is derived from the data.
  int rev = 0;

  /// Milliseconds since epoch, 0 when unknown (older files).
  int created;
  int updated;

  GxSavedPlaylist({
    required this.id,
    required this.name,
    List<String>? paths,
    this.created = 0,
    int? updated,
  }) : _paths = paths ?? <String>[],
       updated = updated ?? created;

  /// The rows, read-only. Use the mutators: they are what bumps [rev].
  List<String> get paths => UnmodifiableListView(_paths);

  int get length => _paths.length;
  bool get isEmpty => _paths.isEmpty;

  void addPath(String path) {
    _paths.add(path);
    rev++;
  }

  void insertPath(int index, String path) {
    _paths.insert(index, path);
    rev++;
  }

  String removePathAt(int index) {
    final gone = _paths.removeAt(index);
    rev++;
    return gone;
  }

  int removeWhere(bool Function(String path) test) {
    final before = _paths.length;
    _paths.removeWhere(test);
    final n = before - _paths.length;
    if (n > 0) rev++;
    return n;
  }

  /// Move one row to another index, the operation a reorder is.
  void move(int from, int to) {
    if (from == to) return;
    final path = _paths.removeAt(from);
    _paths.insert(to, path);
    rev++;
  }

  void setPaths(Iterable<String> next) {
    final copy = List.of(next);
    _paths
      ..clear()
      ..addAll(copy);
    rev++;
  }

  GxSavedPlaylist copy({String? id, String? name, List<String>? paths}) =>
      GxSavedPlaylist(
        id: id ?? this.id,
        name: name ?? this.name,
        paths: List.of(paths ?? this.paths),
        created: created,
        updated: updated,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'paths': paths,
    'created': created,
    'updated': updated,
  };

  /// Tolerant parse: a row without a usable name is dropped (returns null).
  /// Older files have no id, so [fallbackId] is used instead.
  static GxSavedPlaylist? fromJson(Object? j, {String fallbackId = ''}) {
    if (j is! Map) return null;
    final rawName = j['name'];
    if (rawName is! String || rawName.trim().isEmpty) return null;
    final rawId = j['id'];
    final id = rawId is String && rawId.trim().isNotEmpty
        ? rawId.trim()
        : fallbackId;
    if (id.isEmpty) return null;
    final p = j['paths'];
    final c = j['created'];
    final u = j['updated'];
    return GxSavedPlaylist(
      id: id,
      name: rawName.trim(),
      paths: p is List ? p.whereType<String>().toList() : <String>[],
      created: c is int && c > 0 ? c : 0,
      updated: u is int && u > 0 ? u : (c is int && c > 0 ? c : 0),
    );
  }
}
