import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'text_fold.dart';

/// One playable file. Tag fields are filled in lazily by [GxMetadata].
class GxTrack {
  final String path;

  String _title;
  String? _artist, _album, _genre;

  /// The fields a search reads. Each one clears [searchText] when it is set,
  /// so a tag edit refolds that track and only that track. Same shape as
  /// GxEntry: the rule lives with the data, so no call site can fold a track
  /// per keystroke by accident.
  String get title => _title;
  set title(String v) {
    _title = v;
    searchText = null;
  }

  String? get artist => _artist;
  set artist(String? v) {
    _artist = v;
    searchText = null;
  }

  String? get album => _album;
  set album(String? v) {
    _album = v;
    searchText = null;
  }

  String? get genre => _genre;
  set genre(String? v) {
    _genre = v;
    searchText = null;
  }

  /// Title, artist, album and file name folded once, for the playlist search
  /// to look in. Null means it has to be folded again: on the first search
  /// after the track arrives, or after any of its four fields change.
  String? searchText;

  String get folded {
    final cached = searchText;
    if (cached != null) return cached;
    return searchText = foldForSearch(
      '$_title ${_artist ?? ''} ${_album ?? ''} $_fileName',
    );
  }
  int? trackNumber;
  int? year;
  Duration? duration;
  Uint8List? cover;
  bool metaLoaded = false;

  /// Set when the file could not be found or played; skipped on advance.
  bool missing = false;

  /// Set when the file was there and would not play.
  ///
  /// A different mark from [missing] on purpose: a file on a drive that is not
  /// mounted comes back, and a rescan clears that mark because a rescan can fix
  /// it. A file that will not parse is present and broken, a rescan will not
  /// touch it, and offering to remove it from the queue as if it were gone is
  /// the wrong offer. From the person's side the two are one thing - this row
  /// will not play - so they are marked the same way and said differently.
  bool failed = false;

  GxTrack(this.path, this._title);

  factory GxTrack.fromPath(String path) =>
      GxTrack(path, p.basenameWithoutExtension(path));

  /// "Artist \u00b7 Title" when the artist is known, otherwise just the title.
  ///
  /// The middle dot is the product's one separator between two pieces of
  /// metadata: the queue rows, the window title, the tray and the line under
  /// the cover all use it, and the library already did. It cannot be confused
  /// with a hyphen inside a name ("Jay-Z").
  String get display =>
      (artist == null || artist!.isEmpty) ? title : '$artist \u00b7 $title';

  String get _fileName => p.basename(path);

  String get fileName => _fileName;
}
