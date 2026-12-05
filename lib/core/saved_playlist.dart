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
  final List<String> paths;

  /// Milliseconds since epoch, 0 when unknown (older files).
  int created;
  int updated;

  GxSavedPlaylist({
    required this.id,
    required this.name,
    List<String>? paths,
    this.created = 0,
    int? updated,
  }) : paths = paths ?? <String>[],
       updated = updated ?? created;

  int get length => paths.length;
  bool get isEmpty => paths.isEmpty;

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
