import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';

import '../core/library.dart';
import '../core/saved_playlist.dart';
import '../core/track.dart';
import 'bidi_text.dart';
import 'cover_cache.dart';
import 'empty_state.dart';
import 'playlist_picker.dart';
import 'theme.dart';
import 'gx_button.dart';

/// Browse the library by album, artist and folder, plus favorites,
/// recently played and saved playlists.
class LibraryPage extends StatefulWidget {
  final GxLibrary library;
  final GxPalette palette;

  /// Replace the queue with [tracks] and start at [start].
  final Future<void> Function(List<GxTrack> tracks, int start) onPlay;

  /// Append [tracks] to the queue.
  final Future<void> Function(List<GxTrack> tracks) onAdd;

  /// Put [tracks] right after the playing track instead of at the end.
  final Future<void> Function(List<GxTrack> tracks)? onPlayNext;

  /// Pick a folder and scan it; returns a short result message (or null).
  final Future<String?> Function()? onScan;
  final void Function() onChanged;

  /// Test hook: cover loader (defaults to reading tags).
  final Future<Uint8List?> Function(String path)? coverLoader;

  /// The playlist the user is filling, when the library was opened from that
  /// playlist. The chip names it and the add step is already answered.
  final GxSavedPlaylist? targetPlaylist;

  const LibraryPage({
    super.key,
    required this.library,
    required this.palette,
    required this.onPlay,
    required this.onAdd,
    required this.onChanged,
    this.onPlayNext,
    this.onScan,
    this.coverLoader,
    this.targetPlaylist,
  });

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final GxCoverCache _covers = GxCoverCache(loader: widget.coverLoader);
  bool _scanning = false;
  bool _searching = false;
  String _q = '';
  final TextEditingController _searchCtl = gxTextController();
  final FocusNode _searchFocus = FocusNode();

  /// Where the selection goes; null means ask which playlist.
  GxSavedPlaylist? _target;

  @override
  void initState() {
    super.initState();
    _target = widget.targetPlaylist;
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _q = '';
        _searchCtl.clear();
      }
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _searchFocus.requestFocus(),
      );
    }
  }

  GxLibrary get lib => widget.library;
  GxPalette get pal => widget.palette;

  Future<Uint8List?> _cover(String path) => _covers.read(path);

  String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _scan() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _scanning = true);
    final msg = await widget.onScan!();
    if (!mounted) return;
    setState(() => _scanning = false);
    if (msg != null) messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // Read here, above the Scaffold: a Scaffold takes the keyboard's inset away
    // from its body, so a widget inside the body cannot tell that a keyboard is
    // up. Measured: viewInsetsOf inside the results list read 0.0 with a 200
    // tall keyboard on screen.
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    // A pushed route is built by the navigator, above the page that opened it,
    // so it inherits neither the palette theme nor the reading direction. Both
    // have to be supplied here. Without the direction the whole page lays out
    // left to right: an Arabic reader meets the tab strip backwards and the
    // overflow chevron points into the wall the hidden tabs are behind.
    // The page declares its own traversal group: a pushed route inherits neither
    // the group nor the ordered policy from the page that opened it, so the
    // numbers below would be decoration without this.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      // The popup menus this page opens are routes built by the navigator, and a
      // Directionality is not carried across one; this inherited theme is.
      child: GxDirectionTheme(
      rtl: GxL10n.rtl,
      child: Directionality(
      textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Theme(
        data: pal.material(),
        child: DefaultTabController(
          length: 7,
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: pal.panelBg,
              title: _searching
                  ? TextField(
                      controller: _searchCtl,
                      focusNode: _searchFocus,
                      style: TextStyle(color: pal.text, fontSize: 15),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: tr('Search the whole library'),
                        hintStyle: TextStyle(
                          color: pal.quietText,
                          fontSize: 14,
                        ),
                      ),
                      onChanged: (v) => setState(() => _q = v),
                    )
                  : Text(
                      // The count is of rows, and some of them cannot play.
                      // Saying how many is the difference between a library
                      // that shrank and one that lost its drive.
                      // "Library tracks: 5" read like a debug label and
                      // counted rows that cannot play. The header now says the
                      // same thing the queue's header says, in the same shape:
                      // the place, then how many tracks, then what is wrong.
                      lib.missingCount == 0
                          ? '${tr('Library')} \u00b7 ${trTracks(lib.length)}'
                          : '${tr('Library')} \u00b7 ${trTracks(lib.length)}'
                              '  \u00b7  ${lib.missingCount} ${tr('missing')}',
                      style: TextStyle(color: pal.text, fontSize: 16),
                    ),
              actions: [
                GxIconButton(
                  key: const ValueKey('lib-search'),
                  traversalOrder: FocusSlots.librarySearch,
                  tooltip: tr(_searching ? 'Close the search' : 'Search'),
                  icon: Icon(_searching ? Icons.close : Icons.search),
                  onPressed: _toggleSearch,
                ),
                if (widget.onScan != null)
                  GxIconButton(
                    tooltip: tr('Add folder to library'),
                    icon: _scanning
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.create_new_folder),
                    onPressed: _scanning ? null : _scan,
                  ),
              ],
              bottom: _searching
                  ? null
                  : _TabStrip(
                      palette: pal,
                      bar: TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        // 2px tighter per side than the default: at 420 the
                        // Favorites tab was cut by 3.5px at the strip's edge,
                        // and 4px a tab brings it inside without pulling the
                        // next tab in far enough to be cut itself.
                        labelPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                        ),
                        indicatorColor: pal.accent,
                        labelColor: pal.accentText,
                        unselectedLabelColor: pal.text,
                        tabs: [
                          Tab(text: tr('Albums')),
                          Tab(text: tr('Artists')),
                          Tab(text: tr('Genres')),
                          Tab(text: tr('Folders')),
                          Tab(text: tr('Favorites')),
                          Tab(text: tr('Recent')),
                          Tab(text: tr('Playlists')),
                        ],
                      ),
                    ),
            ),
            body: Column(
              children: [
                if (_target != null) _targetChip(),
                Expanded(
                  child: _searching
                      ? _searchResults(keyboardUp)
                      // A playlist and a track are not the same emptiness.
                      // This asks "is the library empty" and a playlist makes
                      // it answer no, so the tabs below draw the four grouping
                      // lists instead - which is why each of them has its own
                      // sentence rather than relying on this one.
                      : lib.length == 0 && lib.playlists.isEmpty
                      ? GxEmptyState(
                          palette: pal,
                          icon: Icons.library_music_outlined,
                          title: tr('Library is empty.'),
                          message: tr(
                            'Add a folder of audio files to fill it.',
                          ),
                          action: widget.onScan == null
                              ? null
                              : FilledButton.icon(
                                  key: const ValueKey('empty-scan'),
                                  onPressed: _scanning ? null : _scan,
                                  icon: const Icon(Icons.create_new_folder),
                                  label: Text(tr('Add folder')),
                                ),
                        )
                      : TabBarView(
                          children: [
                            _albums(),
                            _artists(),
                            _genres(),
                            _folders(),
                            _flat(
                              lib.favoriteEntries(),
                              title: tr('No favorites yet.'),
                              message: tr(
                                'Open a track\'s menu, choose Add favorite, '
                                'and it lands here.',
                              ),
                              icon: Icons.favorite_border,
                            ),
                            _flat(
                              lib.recentEntries(),
                              title: tr('Nothing played yet.'),
                              message: tr(
                                'Play something and it shows up here.',
                              ),
                              icon: Icons.history,
                            ),
                            _playlists(),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
      ),
    );
  }

  /// The destination, shown as a chip so the playlist step is answered before
  /// the first tap. Tapping it changes the destination.
  Widget _targetChip() {
    final t = _target!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: InkWell(
          key: const ValueKey('lib-target-chip'),
          borderRadius: BorderRadius.circular(16),
          onTap: _changeTarget,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: pal.accent),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.playlist_add, size: 16, color: pal.accentText),
                const SizedBox(width: 6),
                Flexible(
                  child: UserText(
                    trAddingTo(t.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: pal.text, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _changeTarget() async {
    final p = await GxPlaylistPicker.show(
      context,
      library: lib,
      paths: const [],
      palette: pal,
      selectOnly: true,
    );
    if (p != null && mounted) setState(() => _target = p);
  }

  /// Flat results across the whole library, whatever the current tab.
  Widget _searchResults(bool keyboardUp) {
    if (_q.trim().isEmpty) {
      return Center(
        child: Text(
          tr('Type to search titles, artists, albums and genres'),
          textAlign: TextAlign.center,
          style: TextStyle(color: pal.quietText),
        ),
      );
    }
    final hits = lib.search(_q);
    if (hits.isEmpty) {
      return GxEmptyState(
        palette: pal,
        icon: Icons.search_off,
        title: tr('Nothing matches that'),
        message: tr('Try a shorter word.'),
        action: FilledButton.tonalIcon(
          key: const ValueKey('empty-clear-search'),
          onPressed: () => setState(() {
            _q = '';
            _searchCtl.clear();
          }),
          // The field clears with an ✕, so the button clears with one too:
          // one action, one glyph.
          icon: const Icon(Icons.close, size: 18),
          label: Text(tr('Clear search')),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              trResults(hits.length),
              style: TextStyle(
                color: pal.quietText,
                fontSize: 12,
              ),
            ),
          ),
        ),
        Expanded(
          child: _EntryList(
            library: lib,
            entries: hits,
            palette: pal,
            fmt: _fmt,
            compactActions: keyboardUp,
            onPlay: (i) =>
                widget.onPlay([for (final e in hits) e.toTrack()], i),
            onAdd: (es) => widget.onAdd([for (final e in es) e.toTrack()]),
            onPlayNext: widget.onPlayNext == null
                ? null
                : (es) => widget.onPlayNext!([for (final e in es) e.toTrack()]),
            onFavoriteChanged: () => setState(widget.onChanged),
            target: _target,
          ),
        ),
      ],
    );
  }

  Widget _art(String path, double size) => FutureBuilder<Uint8List?>(
    future: _cover(path),
    builder: (_, snap) => Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.panelBg,
        border: Border.all(color: pal.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: snap.data != null
          ? Image.memory(
              snap.data!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _noArt(size),
            )
          : _noArt(size),
    ),
  );

  Widget _noArt(double size) => Icon(
    Icons.album,
    size: size * 0.45,
    color: quietTone(pal.text, [pal.panelBg], min: 3.0),
  );

  /// The library groups and sorts albums and artists by its own fallback
  /// names, so those are stored in English; this is the one place they turn
  /// into words a reader sees.
  String _shown(String name) => switch (name) {
    GxLibrary.unknownAlbum => tr('Unknown album'),
    GxLibrary.unknownArtist => tr('Unknown artist'),
    GxLibrary.variousArtists => tr('Various artists'),
    _ => name,
  };

  /// What a tab that groups tracks says when there are no tracks to group.
  ///
  /// Four of these tabs drew nothing at all: a library with a playlist in it and
  /// no tracks - which is what a person sees after deleting their files, or
  /// after a restore that brought the playlists and not the music - showed seven
  /// empty tabs with no sentence and no way in. The library-empty state above
  /// was skipped because it asks for no playlists as well as no tracks.
  Widget _noTracks(String title, String message, IconData icon) =>
      GxEmptyState(
        palette: pal,
        icon: icon,
        title: title,
        message: message,
        action: widget.onScan == null
            ? null
            : FilledButton.icon(
                key: const ValueKey('no-tracks-scan'),
                onPressed: _scanning ? null : _scan,
                icon: const Icon(Icons.create_new_folder),
                label: Text(tr('Add folder')),
              ),
      );

  Widget _albums() {
    final albums = lib.albums();
    if (albums.isEmpty) {
      return _noTracks(
        tr('No albums yet.'),
        tr('A folder of audio files is what fills this.'),
        Icons.album_outlined,
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: albums.length,
      itemBuilder: (_, i) {
        final a = albums[i];
        return InkWell(
          onTap: () => _open(
            _shown(a.name),
            a.tracks.toList(),
            subtitle: _shown(a.artist),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (_, c) => _art(a.tracks.first.path, c.maxWidth),
                ),
              ),
              const SizedBox(height: 6),
              UserText(
                _shown(a.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: pal.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: UserText(
                      _shown(a.artist),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: pal.quietText,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    label: trTracks(a.tracks.length),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.music_note,
                            size: 12,
                            color: quietTone(pal.text, [pal.windowBg], min: 3),
                          ),
                          Text(
                            '${a.tracks.length}',
                            style: TextStyle(
                              color: quietTone(pal.text, [
                                pal.windowBg,
                              ], min: 4.5),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _artists() {
    final artists = lib.artists();
    if (artists.isEmpty) {
      return _noTracks(
        tr('No artists yet.'),
        tr('A folder of audio files is what fills this.'),
        Icons.person_outline,
      );
    }
    return ListView.builder(
      itemCount: artists.length,
      itemBuilder: (_, i) {
        final a = artists[i];
        return ListTile(
          dense: true,
          leading: CircleAvatar(
            backgroundColor: pal.panelBg,
            // A fallback is not a name, so it has no initial: initialling it
            // gives the row a letter that stands for a placeholder phrase
            // ("ف" for فنان غير معروف) beside real initials like A and G.
            child: a.name.isEmpty || a.name == GxLibrary.unknownArtist
                ? Icon(Icons.person_outline, size: 20, color: pal.accentText)
                : Text(
                    a.name[0].toUpperCase(),
                    style: TextStyle(color: pal.accentText),
                  ),
          ),
          title: UserText(_shown(a.name), style: TextStyle(color: pal.text)),
          subtitle: Text(
            '${trAlbums(a.albumCount)}'
            '$trListSeparator'
            '${trTracks(a.tracks.length)}',
            style: TextStyle(
              color: pal.quietText,
              fontSize: 12,
            ),
          ),
          onTap: () => _open(_shown(a.name), a.tracks),
        );
      },
    );
  }

  Widget _genres() {
    final genres = lib.genres();
    if (genres.isEmpty) {
      return _noTracks(
        tr('No genres yet.'),
        tr('Genres come from the tags of the files you add.'),
        Icons.piano,
      );
    }
    return ListView.builder(
      itemCount: genres.length,
      itemBuilder: (_, i) {
        final g = genres[i];
        return ListTile(
          key: ValueKey('genre-${g.name}'),
          dense: true,
          leading: Icon(Icons.piano, color: pal.accentText),
          title: Text(tr(g.name), style: TextStyle(color: pal.text)),
          subtitle: Text(
            trTracks(g.tracks.length),
            style: TextStyle(
              color: pal.quietText,
              fontSize: 12,
            ),
          ),
          onTap: () => _open(g.name, g.tracks),
        );
      },
    );
  }

  Widget _folders() {
    final folders = lib.folders();
    if (folders.isEmpty) {
      return _noTracks(
        tr('No folders yet.'),
        tr('Scan a folder and it is listed here.'),
        Icons.folder_outlined,
      );
    }
    return ListView.builder(
      itemCount: folders.length,
      itemBuilder: (_, i) {
        final f = folders[i];
        // The row used to be the whole path in one line. At 2x in a narrow
        // window a real path is more than twice the width it is given, and a
        // path ellipsizes at its end - the end being the folder's own name, the
        // one part that tells it apart from every sibling. Two folders under
        // the same parent then read identically and the row cannot say which
        // one it opens. So the name leads the row, and the path it came from
        // follows it, kept short from the front: the deepest segments are the
        // ones that separate two folders with the same name.
        final name = _folderName(f.path);
        final gone = !lib.folderOnDisk(f.path);
        return ListTile(
          dense: true,
          leading: Icon(
            gone ? Icons.folder_off : Icons.folder,
            color: gone ? Colors.redAccent : pal.accentText,
          ),
          // A folder that is not on disk says so where the name is, in the same
          // shape the rows inside it use for a file that is gone. Opening it is
          // still allowed: the rows are the person's library, and a folder on a
          // drive that is not mounted comes back with them.
          title: gone
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: UserText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          '  ${tr('(folder missing)')}',
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : UserText(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.text),
                ),
          subtitle: _FolderPath(
            count: trTracks(f.tracks.length),
            path: f.path,
            color: pal.quietText,
          ),
          onTap: () => _open(f.path, f.tracks),
        );
      },
    );
  }

  /// The last segment of a path: the folder's own name.
  static String _folderName(String path) {
    final segs = _pathSegments(path);
    return segs.isEmpty ? path : segs.last;
  }

  /// The last segment of a path, without a trailing separator.


  Widget _flat(
    List<GxEntry> entries, {
    required String title,
    String? message,
    IconData icon = Icons.music_note,
  }) {
    if (entries.isEmpty) {
      // Both arrive already translated: the keys sit at the call sites, where
      // the scan that reads the catalogue can see them.
      return GxEmptyState(
        palette: pal,
        icon: icon,
        title: title,
        message: message,
      );
    }
    return _EntryList(
      entries: entries,
      library: lib,
      palette: pal,
      fmt: _fmt,
      onPlay: (i) => widget.onPlay(entries.map((e) => e.toTrack()).toList(), i),
      onAdd: (es) => widget.onAdd(es.map((e) => e.toTrack()).toList()),
      onPlayNext: widget.onPlayNext == null
          ? null
          : (es) => widget.onPlayNext!(es.map((e) => e.toTrack()).toList()),
      onFavoriteChanged: () => setState(widget.onChanged),
    );
  }

  /// Every track in this playlist is gone: offer the two ways out instead of
  /// opening an empty sheet.
  Future<void> _allMissing(GxSavedPlaylist p) async {
    final n = p.length;
    final action = await showGxDialog<String>(
      context: context,
      palette: pal,
      builder: (ctx) => GxDialogFrame(
        palette: pal,
        // The name is user data and this is the only dialog that puts it in the
        // title, so it is capped: uncapped, a long name at 2x grew the title
        // until the action row was drawn 3px below the dialog's own surface.
        // Two lines is enough to recognise a playlist, and the full name is on
        // the row behind this dialog.
        title: Text(
          p.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: pal.text),
        ),
        body: Text(
          '${tr('None of these tracks can be found')} ($n)',
          style: TextStyle(color: pal.text.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: Text(tr('Cancel')),
          ),
          // Both of these destroy something, so neither wears the accent
          // fill that means "press this, it is safe". The recovery most
          // people want is outlined in the danger tone and says what it
          // removes; the bigger one is plain and names the whole list.
          OutlinedButton(
            key: const ValueKey('all-missing-clear'),
            style: dangerOutlinedStyle(pal),
            onPressed: () => Navigator.of(ctx).pop('clear'),
            child: Text(tr('Remove the missing tracks')),
          ),
          TextButton.icon(
            key: const ValueKey('all-missing-delete'),
            style: dangerButtonStyle(pal),
            onPressed: () => Navigator.of(ctx).pop('delete'),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(tr('Delete the whole playlist')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'clear') {
      lib.removeMissingFrom(p.id);
      setState(widget.onChanged);
    } else if (action == 'delete') {
      final backup = p.copy();
      lib.deletePlaylist(p.id);
      setState(widget.onChanged);
      gxToast(
        context,
        gxActionSnackBar(
          context,
          content: Text('${tr('Deleted')} "${backup.name}"'),
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              lib.restorePlaylist(backup);
              if (mounted) setState(widget.onChanged);
            },
          ),
        ),
      );
    }
  }

  Widget _playlists() {
    final list = lib.playlistsByName();
    return ListView(
      children: [
        for (final s in GxSmart.values)
          ListTile(
            key: ValueKey('lib-smart-${s.name}'),
            dense: true,
            leading: Icon(smartIcon(s), color: pal.accentText),
            title: Text(smartLabel(s), style: TextStyle(color: pal.text)),
            subtitle: Text(
              trTracks(lib.smart(s).length),
              style: TextStyle(
                color: pal.quietText,
                fontSize: 12,
              ),
            ),
            onTap: () {
              final es = [for (final e in lib.smart(s)) e.toTrack()];
              if (es.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('That list is empty'))),
                );
                return;
              }
              widget.onPlay(es, 0);
              Navigator.of(context).maybePop();
            },
          ),
        const Divider(height: 1),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Text(
              tr('No saved playlists. Use "Save playlist" in the player menu.'),
              style: TextStyle(color: pal.quietText),
            ),
          ),
        for (final p in list)
          Builder(
            builder: (_) {
              final miss = lib.missingCountIn(p);
              final dupes = lib.duplicateCount(p);
              // Every track gone is a different state from some gone, so the
              // mark escalates with the words instead of staying amber.
              final severe = miss > 0 && miss == p.length;
              return ListTile(
                key: ValueKey('lib-pl-${p.id}'),
                dense: true,
                leading: Icon(Icons.queue_music, color: pal.accentText),
                title: UserText(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: pal.text),
                ),
                subtitle: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (miss > 0) ...[
                      Tooltip(
                        message: '$miss ${tr('missing')}',
                        child: Icon(
                          // Filled when every track is gone, ring when some
                          // are: the shape carries the severity for anyone who
                          // cannot read the two hues apart.
                          severe ? Icons.error : Icons.error_outline,
                          key: ValueKey('lib-pl-miss-${p.id}'),
                          size: 16,
                          color: severe ? pal.alertText : Colors.amber.shade600,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        p.length == 0
                            ? tr('Empty playlist')
                            : miss > 0 && miss == p.length
                            ? '${trTracks(p.length)} \u00b7 ${tr('all missing')}'
                            : miss > 0
                            ? '${trTracks(p.length)} \u00b7 $miss ${tr('missing')}'
                            : trTracks(p.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: severe
                              ? pal.alertText
                              : pal.quietText,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                onTap: () {
                  if (miss > 0 && miss == p.length) {
                    _allMissing(p);
                    return;
                  }
                  if (p.paths.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr('Playlist is empty'))),
                    );
                    return;
                  }
                  final es = [
                    for (final path in p.paths)
                      lib.entries[path]?.toTrack() ?? GxTrack.fromPath(path),
                  ];
                  widget.onPlay(es, 0);
                  Navigator.of(context).maybePop();
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: tr('Playlist actions'),
                      onSelected: (v) async {
                        switch (v) {
                          case 'rename':
                            final n = await _askName(
                              tr('Rename playlist'),
                              initial: p.name,
                              taken: (x) =>
                                  lib.playlistNameTaken(x, exceptId: p.id),
                            );
                            if (n != null) lib.renamePlaylist(p.id, n);
                            setState(widget.onChanged);
                          case 'duplicate':
                            lib.duplicatePlaylist(p.id);
                            setState(widget.onChanged);
                          case 'missing':
                            lib.removeMissingFrom(p.id);
                            setState(widget.onChanged);
                          case 'dupes':
                            lib.dedupePlaylist(p.id);
                            setState(widget.onChanged);
                          case 'delete':
                            final backup = p.copy();
                            lib.deletePlaylist(p.id);
                            setState(widget.onChanged);
                            gxToast(
                              context,
                              gxActionSnackBar(
                                context,
                                content: Text(
                                  '${tr('Deleted')} "${backup.name}"',
                                ),
                                action: SnackBarAction(
                                  label: tr('Undo'),
                                  onPressed: () {
                                    lib.restorePlaylist(backup);
                                    if (mounted) setState(widget.onChanged);
                                  },
                                ),
                              ),
                            );
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'rename',
                          child: Text(tr('Rename')),
                        ),
                        PopupMenuItem(
                          value: 'duplicate',
                          child: Text(tr('Duplicate')),
                        ),
                        if (miss > 0 || dupes > 0) ...[
                          const PopupMenuDivider(),
                          if (miss > 0)
                            PopupMenuItem(
                              value: 'missing',
                              child: Text('${tr('Remove missing')} ($miss)'),
                            ),
                          if (dupes > 0)
                            PopupMenuItem(
                              value: 'dupes',
                              child: Text(
                                '${tr('Remove duplicates')} ($dupes)',
                              ),
                            ),
                        ],
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: pal.dangerText,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                tr('Delete'),
                                style: TextStyle(color: pal.dangerText),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Future<String?> _askName(
    String title, {
    String initial = '',
    bool Function(String name)? taken,
  }) async {
    final ctl = gxTextController(initial);
    String? error;
    final v = await showGxDialog<String>(
      context: context,
      palette: pal,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void submit() {
            final x = ctl.text.trim();
            if (taken != null && taken(x)) {
              setD(() => error = tr('That name is already used'));
              return;
            }
            Navigator.of(ctx).pop(x);
          }

          return GxDialogFrame(
            palette: pal,
            title: Text(title),
            body: TextField(
              controller: ctl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Name'),
                errorText: error,
              ),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('Cancel')),
              ),
              FilledButton(onPressed: submit, child: Text(tr('Save'))),
            ],
          );
        },
      ),
    );
    final n = v?.trim();
    return (n == null || n.isEmpty) ? null : n;
  }

  void _open(String title, List<GxEntry> entries, {String? subtitle}) {
    showGxSheet<void>(
      context: context,
      palette: pal,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.windowBg,
      // A plain sized list rather than a DraggableScrollableSheet: the handle
      // takes the top of the sheet, and a draggable scroll sheet under it lays
      // its rows out at the bottom, leaving a gap between the handle and the
      // first row. The sheet hugs its rows up to a cap, so an album with one
      // track does not open a sheet of mostly empty panel.
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.62,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: UserText(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: pal.text,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: subtitle == null
                    ? null
                    : UserText(
                        subtitle,
                        style: TextStyle(
                          color: pal.quietText,
                        ),
                      ),
              ),
              Flexible(
                child: _EntryList(
                  shrinkWrap: true,
                  entries: entries,
                  library: lib,
                  palette: pal,
                  fmt: _fmt,
                  onPlay: (i) {
                    widget.onPlay(entries.map((e) => e.toTrack()).toList(), i);
                    Navigator.of(ctx).pop();
                    Navigator.of(context).maybePop();
                  },
                  onPlayNext: widget.onPlayNext == null
                      ? null
                      : (es) => widget.onPlayNext!(
                          es.map((e) => e.toTrack()).toList(),
                        ),
                  onAdd: (es) {
                    widget.onAdd(es.map((e) => e.toTrack()).toList());
                    Navigator.of(ctx).pop();
                  },
                  onFavoriteChanged: () => setState(widget.onChanged),
                  target: _target,
                  inSheet: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A scrollable tab strip that says it scrolls: when tabs sit past the edge,
/// a fade on that edge marks them. Without it a narrow phone hides the last
/// tabs behind nothing at all, and a tab nobody finds is a tab nobody uses.
class _TabStrip extends StatefulWidget implements PreferredSizeWidget {
  const _TabStrip({required this.bar, required this.palette});

  final TabBar bar;
  final GxPalette palette;

  @override
  Size get preferredSize => bar.preferredSize;

  @override
  State<_TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<_TabStrip> {
  bool _more = false;
  bool _before = false;
  bool _queued = false;

  /// Move the strip on by one tab. Scrolling by finger works too; this is for
  /// the reader who does not know the strip moves at all.
  void _next() {
    final c = DefaultTabController.maybeOf(context);
    if (c == null || c.index >= c.length - 1) return;
    c.animateTo(c.index + 1);
  }

  void _read(ScrollMetrics m) {
    final more = m.extentAfter > 1;
    // Tabs behind the start edge too: once the strip is scrolled, the tab it
    // cuts at that edge is cut mid-word, and a tab that loses its last letter
    // reads as a different word. Both edges need the fade, not just the one
    // the chevron points at.
    final before = m.extentBefore > 1;
    if ((more == _more && before == _before) || _queued) return;
    // Metrics arrive during layout; rebuilding there would be a setState
    // during build, so the change waits one frame.
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) {
        setState(() {
          _more = more;
          _before = before;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.palette.panelBg;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        _read(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          _read(n.metrics);
          return false;
        },
        // The chevron gets its own slot outside the strip rather than sitting
        // over it: a button floating above a tab shares its hit area with the
        // tab, and a thumb aiming at the tab edge would scroll instead.
        child: Row(
          children: [
            Expanded(
              child: Stack(
                children: [
                  widget.bar,
                  if (_more)
                    // Softens the tab that the strip cuts at this edge, so the
                    // cut reads as "more to the right" and not as a clipping
                    // bug.
                    PositionedDirectional(
                      key: const ValueKey('lib-tabs-fade-end'),
                      end: 0,
                      top: 0,
                      bottom: 0,
                      width: 32,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: AlignmentDirectional.centerStart,
                              end: AlignmentDirectional.centerEnd,
                              // Fully opaque over the outer 45%: a tab cut
                              // mid-word has to dissolve into the edge, not
                              // end crisply, or its last letter reads as a
                              // different word: a tab ending in ة loses it and
                              // reads as a different label.
                              colors: [base.withValues(alpha: 0), base, base],
                              stops: const [0, 0.55, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_before)
                    // The same treatment at the start edge, for the tab the
                    // strip cuts when it is scrolled away from its first tab.
                    PositionedDirectional(
                      key: const ValueKey('lib-tabs-fade-start'),
                      start: 0,
                      top: 0,
                      bottom: 0,
                      width: 32,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: AlignmentDirectional.centerEnd,
                              end: AlignmentDirectional.centerStart,
                              colors: [base.withValues(alpha: 0), base, base],
                              stops: const [0, 0.55, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // The slot is always reserved, so showing the button cannot
            // change the strip's width and re-trigger the metrics check.
            SizedBox(
              width: 40,
              child: _more
                  ? DecoratedBox(
                      key: const ValueKey('lib-tabs-more'),
                      decoration: BoxDecoration(
                        color: base,
                        border: BorderDirectional(
                          start: BorderSide(
                            color: widget.palette.border.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                      // The fade alone is invisible when the hidden tabs start
                      // past the edge, so the affordance is something to press.
                      child: GxIconButton(
                        key: const ValueKey('lib-tabs-next'),
                        traversalOrder: FocusSlots.libraryMoreTabs,
                        tooltip: tr('More tabs'),
                        padding: EdgeInsets.zero,
                        visualDensity: gxCompact,
                        iconSize: 18,
                        icon: Icon(
                          // chevron_right mirrors itself under RTL, so this one
                          // icon points at the hidden edge in both directions:
                          // right when the hidden tabs are to the right, left
                          // when they are to the left. Picking the left chevron
                          // by hand for RTL mirrored it twice and left the
                          // arrow pointing away from the tabs it offers.
                          Icons.chevron_right,
                          color: widget.palette.text.withValues(alpha: 0.8),
                        ),
                        onPressed: _next,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryList extends StatefulWidget {
  final List<GxEntry> entries;
  final GxLibrary library;
  final GxPalette palette;
  final String Function(Duration) fmt;
  final void Function(int index) onPlay;
  final void Function(List<GxEntry> entries) onAdd;
  final Future<void> Function(List<GxEntry> entries)? onPlayNext;
  final VoidCallback onFavoriteChanged;

  /// The playlist the selection goes to, when the library was opened to fill
  /// one. Null means ask which playlist.
  final GxSavedPlaylist? target;

  /// True when this list is the body of a sheet. A toast raised from inside a
  /// sheet is painted behind it, so the sheet has to close first.
  final bool inSheet;

  /// Size to the rows instead of filling the space given: an album with one
  /// track should not open a sheet of mostly empty panel.
  final bool shrinkWrap;

  /// One row of icons instead of the two rows of labelled buttons. Set while the
  /// keyboard is up, where the labelled block takes half the room the results
  /// have left - see the block in the state's build.
  final bool compactActions;

  const _EntryList({
    required this.entries,
    this.shrinkWrap = false,
    required this.library,
    required this.palette,
    required this.fmt,
    required this.onPlay,
    required this.onAdd,
    this.onPlayNext,
    required this.onFavoriteChanged,
    this.target,
    this.inSheet = false,
    this.compactActions = false,
  });
  @override
  State<_EntryList> createState() => _EntryListState();
}

class _EntryListState extends State<_EntryList> {
  /// Narrowest title box the row accepts before a trailing control moves into
  /// the overflow. Measured on CI (frames/row_ink_test.dart), not computed.
  static const _titleFloor = 90.0;
  bool _selecting = false;
  final Set<String> _sel = {};

  GxPalette get pal => widget.palette;

  void _toggle(String path) {
    setState(() {
      if (!_sel.remove(path)) _sel.add(path);
    });
  }

  void _start(String path) {
    setState(() {
      _selecting = true;
      _sel.add(path);
    });
  }

  void _cancel() {
    setState(() {
      _selecting = false;
      _sel.clear();
    });
  }

  /// The selected entries, in list order.
  List<GxEntry> get _picked => [
    for (final e in widget.entries)
      if (_sel.contains(e.path)) e,
  ];

  Future<void> _addPickedToPlaylist() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final paths = [for (final e in picked) e.path];
    final target = widget.target;
    if (target != null) {
      final n = widget.library.addToPlaylist(target.id, paths);
      widget.onFavoriteChanged();
      if (mounted) {
        _cancel();
        // The sheet would hide the confirmation, so it closes on the same tap.
        if (widget.inSheet) Navigator.of(context).maybePop();
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              n == 0
                  ? '${tr('Already in')} "${target.name}"'
                  : '${trTracks(n)} ${tr('added to')} "${target.name}"',
            ),
          ),
        );
      }
      return;
    }
    await GxPlaylistPicker.show(
      context,
      library: widget.library,
      paths: paths,
      palette: pal,
      onChanged: widget.onFavoriteChanged,
    );
    if (mounted) _cancel();
  }

  /// Take the selected tracks out of the library.
  ///
  /// The dialog says what actually happens rather than asking "delete?", and
  /// the undo restores the entries exactly. A rescan of the folder brings a
  /// forgotten file back, which is the way back that outlives the toast.
  Future<void> _forgetPicked() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final ok = await showGxDialog<bool>(
      context: context,
      palette: pal,
      builder: (ctx) => GxDialogFrame(
        palette: pal,
        title: Text(tr('Remove from library')),
        body: Text(
          tr(
            'The track leaves the library, but a playlist that contains it '
            'keeps the row and shows it as missing. The file stays on disk. '
            'You can undo this.',
          ),
          style: TextStyle(color: pal.text.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const ValueKey('lib-forget-confirm'),
            style: dangerFilledStyle(pal),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Remove')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final f = widget.library.forgetEntries([for (final e in picked) e.path]);
    widget.onFavoriteChanged();
    if (mounted) {
      _cancel();
      if (widget.inSheet) Navigator.of(context).maybePop();
      gxToast(
        context,
        gxActionSnackBar(
          context,
          content: Text(
            '${tr('Removed from the library')}: ${f.entries.length}',
          ),
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              widget.library.restoreEntries(f);
              widget.onFavoriteChanged();
            },
          ),
        ),
      );
    }
  }

  Future<void> _playPickedNext() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    await widget.onPlayNext!(picked);
    if (mounted) _cancel();
  }

  void _addPickedToQueue() {
    final picked = _picked;
    if (picked.isEmpty) return;
    widget.onAdd(picked);
    _cancel();
  }

  Widget _selectionBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: pal.accent),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${tr('Selected')}: ${_sel.length}',
            style: TextStyle(color: pal.text, fontSize: 12),
          ),
          if (widget.onPlayNext != null)
            GxFocusSlot(
              slot: FocusSlots.libSelection(0),
              child: TextButton(
              style: TextButton.styleFrom(
                visualDensity: gxCompact,
                minimumSize: const Size(0, 30),
              ),
              onPressed: _sel.isEmpty ? null : _playPickedNext,
              child: Text(tr('Play next')),
            )),
          GxFocusSlot(
            slot: FocusSlots.libSelection(1),
            child: TextButton(
            style: TextButton.styleFrom(
              visualDensity: gxCompact,
              minimumSize: const Size(0, 30),
            ),
            onPressed: _sel.isEmpty ? null : _addPickedToPlaylist,
            child: Text(tr('Add to playlist')),
          )),
          GxFocusSlot(
            slot: FocusSlots.libSelection(2),
            child: TextButton(
            style: TextButton.styleFrom(
              visualDensity: gxCompact,
              minimumSize: const Size(0, 30),
            ),
            onPressed: _sel.isEmpty ? null : _addPickedToQueue,
            child: Text(tr('Add to queue')),
          )),
          GxFocusSlot(
            slot: FocusSlots.libSelection(3),
            child: TextButton.icon(
            key: const ValueKey('lib-forget'),
            style: dangerButtonStyle(pal).copyWith(
              visualDensity: gxCompact,
              minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
            ),
            onPressed: _sel.isEmpty ? null : _forgetPicked,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(tr('Remove from library')),
          )),
          GxFocusSlot(
            slot: FocusSlots.libSelection(4),
            child: TextButton(
            style: TextButton.styleFrom(
              visualDensity: gxCompact,
              minimumSize: const Size(0, 30),
            ),
            onPressed: _cancel,
            child: Text(tr('Done')),
          )),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (_selecting)
          _selectionBar()
        else if (widget.compactActions)
          // With the keyboard up the results are what the keyboard is for, and
          // this block is two full rows at 2x - 100 of the 200 the floor leaves
          // above a 280 tall keyboard - which left the results list 11 px of
          // window and nothing readable in it. One row of icons, each keeping its
          // name as its semantics label, gives the list 64 px back there and 53 at
          // a 200 tall keyboard; no action is dropped, so nothing becomes
          // unreachable to buy the room.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                GxIconButton(
                  key: const ValueKey('lib-play-all'),
                  tooltip: tr('Play all'),
                  icon: const Icon(Icons.play_arrow),
                  onPressed: () => widget.onPlay(0),
                ),
                GxIconButton(
                  key: const ValueKey('lib-add-queue'),
                  tooltip: tr('Add to queue'),
                  icon: const Icon(Icons.playlist_add),
                  onPressed: () => widget.onAdd(widget.entries),
                ),
                if (widget.onPlayNext != null)
                  GxIconButton(
                    key: const ValueKey('lib-play-next'),
                    tooltip: tr('Play next'),
                    icon: const Icon(Icons.playlist_play),
                    onPressed: () => widget.onPlayNext!(widget.entries),
                  ),
              ],
            ),
          )
        else
          // Two full-width rows on purpose rather than a wrap: a wrap put the
          // third action alone on a line at 420 wide, which reads as a button
          // that fell off the others.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => widget.onPlay(0),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(
                          tr('Play all'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => widget.onAdd(widget.entries),
                        icon: const Icon(Icons.playlist_add),
                        label: Text(
                          tr('Add to queue'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.onPlayNext != null) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => widget.onPlayNext!(widget.entries),
                      icon: const Icon(Icons.playlist_play),
                      label: Text(
                        tr('Play next'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        widget.shrinkWrap
            ? Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.entries.length,
                  itemBuilder: _row,
                ),
              )
            : Expanded(
                child: ListView.builder(
                  itemCount: widget.entries.length,
                  itemBuilder: _row,
                ),
              ),
      ],
    );
  }

  Widget _row(BuildContext _, int i) {
    final e = widget.entries[i];
    final fav = widget.library.favorites.contains(e.path);
    final picked = _sel.contains(e.path);
    return LayoutBuilder(builder: (context, box) {
    // The title is what the row exists for, so the trailing controls give way
    // to it: the overflow always stays, the favourite heart stays only on a
    // favourited track (so it can be undone; an unfavourited track is
    // favourited from the overflow), and the duration drops into the overflow
    // when the title box would fall under _titleFloor.
    const padding = 56.0, menuW = 48.0, heartW = 40.0, durW = 36.0;
    var room = box.maxWidth - padding - menuW - _titleFloor;
    final showHeart = fav && room >= heartW;
    if (showHeart) room -= heartW;
    final showDuration = e.durationMs != null && room >= durW;
    final durationText = e.durationMs == null
        ? null
        : widget.fmt(Duration(milliseconds: e.durationMs!));
    return ListTile(
      dense: true,
      selected: _selecting && picked,
      leading: _selecting
          ? Checkbox(
              value: picked,
              visualDensity: VisualDensity.compact,
              onChanged: (_) => _toggle(e.path),
            )
          : null,
      // A row whose file is gone says so, in the words and the strike the
      // queue and the up-next sheet already use, and it does not pretend to
      // play. Two pieces, not one string: a Latin title and an Arabic marker in
      // one Text resolve their own order and one strike runs through both.
      title: e.missing
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: UserText(
                    e.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                ),
                Text(
                  '  ${tr('(file missing)')}',
                  style: const TextStyle(
                    color: Colors.redAccent,
                    fontSize: 12,
                  ),
                ),
              ],
            )
          : UserText(
              e.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: pal.text),
            ),
      subtitle: UserText(
        [
          if (e.artist != null) e.artist!,
          if (e.album != null) e.album!,
        ].join('  \u00b7  '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: pal.quietText, fontSize: 12),
      ),
      trailing: _selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDuration)
                  Text(
                    durationText!,
                    style: TextStyle(
                      color: pal.quietText,
                      fontSize: 12,
                    ),
                  ),
                if (showHeart)
                GxIconButton(
                  tooltip: tr(fav ? 'Remove favorite' : 'Add favorite'),
                  visualDensity: gxCompact,
                  icon: Icon(
                    fav ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: fav ? pal.accentText : pal.text,
                  ),
                  onPressed: () {
                    widget.library.toggleFavorite(e.path);
                    setState(() {});
                    widget.onFavoriteChanged();
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: tr('Song actions'),
                  icon: Icon(Icons.more_vert, size: 18, color: pal.text),
                  padding: EdgeInsets.zero,
                  onSelected: (v) {
                    switch (v) {
                      case 'fav':
                        widget.library.toggleFavorite(e.path);
                        setState(() {});
                        widget.onFavoriteChanged();
                      case 'next':
                        widget.onPlayNext?.call([e]);
                      case 'queue':
                        widget.onAdd([e]);
                      case 'playlist':
                        GxPlaylistPicker.show(
                          context,
                          library: widget.library,
                          paths: [e.path],
                          palette: pal,
                          onChanged: widget.onFavoriteChanged,
                        );
                    }
                  },
                  itemBuilder: (_) => [
                    // Always reachable here, whether or not the heart shows.
                    PopupMenuItem(
                      value: 'fav',
                      child: Text(tr(fav ? 'Remove favorite' : 'Add favorite')),
                    ),
                    if (durationText != null && !showDuration)
                      PopupMenuItem(enabled: false, child: Text(durationText)),
                    if (widget.onPlayNext != null)
                      PopupMenuItem(
                        value: 'next',
                        child: Text(tr('Play next')),
                      ),
                    PopupMenuItem(
                      value: 'queue',
                      child: Text(tr('Add to queue')),
                    ),
                    PopupMenuItem(
                      value: 'playlist',
                      child: Text(tr('Add to playlist')),
                    ),
                  ],
                ),
              ],
            ),
      // Selecting is still allowed - a dead row is exactly what someone picks
      // out to remove - but playing it is not.
      onTap: e.missing && !_selecting
          ? null
          : () {
              if (_selecting) {
                _toggle(e.path);
              } else {
                widget.onPlay(i);
              }
            },
      onLongPress: () => _start(e.path),
    );
    });
  }
}

/// The segments of a path, separator-agnostic and without empty pieces, so a
/// Windows path and a POSIX path are read the same way.
List<String> _pathSegments(String path) => path
    .split(RegExp(r'[\\/]+'))
    .where((s) => s.isNotEmpty)
    .toList();

/// The path a folder came from, under its count, fitted to the width it is given.
///
/// A path is the longest string in the library that is not a track name, and at
/// 2x in a narrow window it is more than twice the width of its row. Left to a
/// Text, it ellipsizes at its end - which is the folder's own name, the part
/// that tells it apart from its siblings. The name now leads the row, so this
/// line only has to keep enough of the parent chain to separate two folders with
/// the same name, and it drops whole leading segments until what is left fits:
/// measured with a TextPainter against the width the row actually gives it, at
/// the text scale in force, rather than against a character budget that would be
/// wrong in one of the two languages.
class _FolderPath extends StatelessWidget {
  const _FolderPath({
    required this.count,
    required this.path,
    required this.color,
  });

  final String count;
  final String path;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: color, fontSize: 12);
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    // The name is on the row's title line, so it is not repeated here.
    final segs = _pathSegments(path);
    final parent = segs.length > 1 ? segs.sublist(0, segs.length - 1) : <String>[];
    final sep = trListSeparator;

    double widthOf(String s) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: style),
        textDirection: dir,
        maxLines: 1,
        textScaler: scaler,
      )..layout();
      return tp.width;
    }

    // The count keeps its own line of text, so a reader - or a test - can still
    // find it on its own; the path is fitted into what is left beside it.
    return LayoutBuilder(builder: (context, box) {
      String fit(double avail) {
        var text = '';
        for (var keep = parent.length; keep >= 1; keep--) {
          final tail = parent.sublist(parent.length - keep).join('/');
          text = keep == parent.length ? tail : '…/$tail';
          if (widthOf(text) <= avail) break;
        }
        return text;
      }

      final countText = Text(count, style: style);
      if (parent.isEmpty) return countText;
      final avail = box.maxWidth - widthOf(count) - widthOf(sep) - 2;
      if (avail <= 0) return countText;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          countText,
          Text(sep, style: style),
          Flexible(
            child: Text(
              fit(avail),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      );
    });
  }
}
