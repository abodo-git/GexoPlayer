import 'package:material_ui/material_ui.dart';

import '../core/library.dart';
import '../core/saved_playlist.dart';
import '../core/strings.dart';
import 'bidi_text.dart';
import 'empty_state.dart';
import 'theme.dart';
import 'gx_button.dart';
import '../core/text_fold.dart';

/// Playlist names folded once each, keyed by the name itself: a rename makes a
/// new key, so it refolds, and a keystroke folds nothing.
final GxFoldCache _nameFolds = GxFoldCache();

/// Icon and label for the computed lists, shared by the player and the library.
IconData smartIcon(GxSmart s) => switch (s) {
  GxSmart.favorites => Icons.favorite,
  GxSmart.recentlyPlayed => Icons.history,
  GxSmart.mostPlayed => Icons.trending_up,
  // Not Icons.fiber_new: that glyph spells the word NEW, and no catalogue
  // can translate a word drawn inside an icon. An Arabic row showed "NEW".
  GxSmart.recentlyAdded => Icons.library_add,
};

String smartLabel(GxSmart s) => switch (s) {
  GxSmart.favorites => tr('Favorites'),
  GxSmart.recentlyPlayed => tr('Recently played'),
  GxSmart.mostPlayed => tr('Most played'),
  GxSmart.recentlyAdded => tr('Recently added'),
};

/// Bottom sheet that adds one or more track paths to a playlist, with a
/// "new playlist" escape hatch. Shared by the library and the player.
class GxPlaylistPicker {
  /// Returns the playlist the paths landed in, or null when cancelled.
  static Future<GxSavedPlaylist?> show(
    BuildContext context, {
    required GxLibrary library,
    required List<String> paths,
    required GxPalette palette,
    void Function()? onChanged,
    bool selectOnly = false,
  }) {
    if (paths.isEmpty && !selectOnly) return Future.value(null);
    // The sheet's filter lives in this call, so it starts empty every time the
    // sheet is opened and does not outlive it.
    var query = '';
    return showGxSheet<GxSavedPlaylist>(
      context: context,
      palette: palette,
      isScrollControlled: true,
      backgroundColor: palette.windowBg,
      // The body is a plain scroll view now, so the handle composes: it is the
      // one dismissal route a list cannot swallow.
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final all = library.playlistsByName();
          final filtering = query.trim().isNotEmpty;
          final q = foldQuery(query);
          final shown = filtering
              ? all.where((p) => _nameFolds.of(p.name).contains(q)).toList()
              : all;
          // Hugs its content: three rows do not need most of the screen, and
          // a long list stops growing here and scrolls instead.
          //
          // A bottom sheet does not move for the keyboard on its own: Material
          // leaves that inset to the sheet's own content, and this is the one
          // sheet in the app with a text field in it. Without it the sheet
          // stayed 134..480 of a 480-tall window while the keyboard covered
          // 280..480, so the filter field, every row and the pinned "New
          // playlist" row were all behind the keyboard - measured at the floor
          // at 2x, where that row is the only way to make a playlist.
          //
          // The cap comes from the space above the keyboard, not from the
          // window: 62% of 480 is 298, more than the 280 that is left, so the
          // old cap did not bind and the sheet grew past the keyboard. With the
          // keyboard up the sheet may use what is left (less the drag handle
          // and a margin), because a filter sheet over a halved window has
          // nothing to spare.
          final insets = MediaQuery.viewInsetsOf(ctx).bottom;
          final window = MediaQuery.sizeOf(ctx).height;
          final avail = window - insets;
          final maxHeight = insets > 0 ? avail - 24 : window * 0.62;
          // The row that makes a new playlist is pinned under the list while
          // there is room for it. At 2x its own parts come to 191 - the drag
          // handle 24, the header 55, the filter field 50, the gaps and the
          // divider 7, the row 55 - so a window that leaves less than 240 above
          // the keyboard cannot hold them and a pinned row overflows the sheet
          // instead of being reachable. Measured at the floor with a 280 tall
          // keyboard: 200 left, and the sheet overflowed by 15 px with the row
          // drawn past the keyboard. Below that line the row scrolls with the
          // list, which keeps it reachable and keeps the header and the close
          // button - the two things a full-window panel must not lose.
          final pinNew = avail >= 240;
          return SafeArea(
            top: false,
            // The sheet's content sits above the keyboard rather than behind it.
            minimum: EdgeInsets.only(bottom: insets),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Pinned: the title and the count are what tell the user
                  // what this sheet is doing once the list is scrolled.
                  ListTile(
                    // With the keyboard up the sheet has half a window to spend
                    // and the count is the cheapest thing in it: at the floor at
                    // 2x the header cost 120 of the 280 left, which left the
                    // list a 22 px sliver of one row - measured - and the row
                    // under the finger is what the keyboard is for. The title
                    // and the close button stay: they say what this sheet is and
                    // how to leave it.
                    dense: insets > 0,
                    title: Text(
                      tr('Add to playlist'),
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: selectOnly || insets > 0
                        ? null
                        : Text(
                            trTracks(paths.length),
                            style: TextStyle(
                              color: palette.quietText,
                              fontSize: 12,
                            ),
                          ),
                    trailing: GxIconButton(
                      tooltip: tr('Close'),
                      icon: Icon(Icons.close, color: palette.text),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                  // Only worth a field once the list is long enough that
                  // scanning it is work.
                  if (all.length > 5)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                      child: TextField(
                        key: const ValueKey('pick-search'),
                        style: TextStyle(color: palette.text, fontSize: 14),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(
                            Icons.search,
                            size: 18,
                            color: palette.quietText,
                          ),
                          hintText: tr('Find a playlist'),
                          hintStyle: TextStyle(
                            color: palette.quietText,
                            fontSize: 13,
                          ),
                          suffixText: filtering
                              ? '${shown.length}/${all.length}'
                              : null,
                        ),
                        onChanged: (v) => setSheet(() => query = v),
                      ),
                    ),
                  Flexible(
                    child: all.isEmpty
                        // No playlists at all: the row below is the way out, so
                        // say so instead of showing an empty panel.
                        ? GxEmptyState(
                            palette: palette,
                            icon: Icons.queue_music,
                            title: tr('No playlists yet'),
                            message: tr('Make one below to get started.'),
                            fill: false,
                          )
                        : shown.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                            child: Text(
                              tr('No playlist matches that name'),
                              style: TextStyle(
                                color: palette.text.withValues(alpha: 0.7),
                                fontSize: 13,
                              ),
                            ),
                          )
                        : ListView(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            children: [
                              for (final p in shown)
                                ListTile(
                                  key: ValueKey('pick-${p.id}'),
                                  dense: true,
                                  leading: Icon(
                                    Icons.queue_music,
                                    color: palette.accent,
                                  ),
                                  title: UserText(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: palette.text),
                                  ),
                                  subtitle: Text(
                                    // The same words the library uses for a
                                    // playlist with nothing in it.
                                    p.length == 0
                                        ? tr('Empty playlist')
                                        : trTracks(p.length),
                                    style: TextStyle(
                                      color: palette.text.withValues(
                                        alpha: 0.6,
                                      ),
                                      fontSize: 12,
                                    ),
                                  ),
                                  onTap: () {
                                    if (selectOnly) {
                                      Navigator.of(ctx).pop(p);
                                      return;
                                    }
                                    final n = library.addToPlaylist(
                                      p.id,
                                      paths,
                                    );
                                    onChanged?.call();
                                    Navigator.of(ctx).pop(p);
                                    // Say where they went: the sheet closes on
                                    // the same tap, so the destination would
                                    // otherwise vanish.
                                    ScaffoldMessenger.maybeOf(
                                      context,
                                    )?.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          n == 0
                                              ? '${tr('Already in')} "${p.name}"'
                                              : '${trTracks(n)} ${tr('added to')} "${p.name}"',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              if (!pinNew)
                                _newRow(ctx, library, palette, paths, onChanged,
                                    context),
                            ],
                          ),
                  ),
                  if (pinNew) const Divider(height: 1),
                  // Pinned at the bottom: with a long list this is the row the
                  // user is most likely to want and least likely to find by
                  // scrolling to the end. When the keyboard leaves no room to
                  // pin it, it is the last row of the list instead - see pinNew.
                  if (pinNew)
                    _newRow(
                        ctx, library, palette, paths, onChanged, context),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The row that makes a new playlist: pinned under the list, or the last row
  /// of the list when the keyboard leaves no room to pin it. One widget for
  /// both, so the two places cannot drift apart.
  static Widget _newRow(BuildContext ctx, GxLibrary library, GxPalette palette,
          List<String> paths, void Function()? onChanged, BuildContext outer) =>
      ListTile(
        key: const ValueKey('pick-new'),
        dense: true,
        leading: Icon(Icons.add, color: palette.text),
        title: Text(tr('New playlist'), style: TextStyle(color: palette.text)),
        onTap: () => _newPlaylist(
          ctx,
          library: library,
          palette: palette,
          paths: paths,
          onChanged: onChanged,
          outer: outer,
        ),
      );

  static Future<void> _newPlaylist(
    BuildContext ctx, {
    required GxLibrary library,
    required GxPalette palette,
    required List<String> paths,
    void Function()? onChanged,
    required BuildContext outer,
  }) async {
    // A name that is already used is answered inside the dialog that asked for
    // it. A toast would be raised while the picker still owns the screen, and
    // a toast under a sheet is a toast nobody sees.
    var typed = '';
    var taken = false;
    // Read before the dialog, not after it: the await inside the loop is an
    // async gap, and a BuildContext read after one may already be gone. The
    // state itself is still checked for mounted before it is used.
    final messenger = ScaffoldMessenger.maybeOf(outer);
    while (true) {
      final ctl = gxTextController(typed);
      final answer = await showGxDialog<String>(
        context: ctx,
        palette: palette,
        builder: (d) => StatefulBuilder(
          builder: (d, setD) => GxDialogFrame(
            palette: palette,
            title: Text(tr('New playlist')),
            body: TextField(
              key: const ValueKey('new-playlist-name'),
              controller: ctl,
              autofocus: true,
              style: TextStyle(color: palette.text),
              decoration: InputDecoration(
                hintText: tr('Name'),
                errorText: taken ? tr('That name is already used') : null,
              ),
              onChanged: (_) => setD(() {}),
              onSubmitted: (v) {
                if (ctl.text.trim().isNotEmpty) Navigator.of(d).pop(v);
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(d).pop(),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: ctl.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(d).pop(ctl.text),
                child: Text(tr('Save')),
              ),
            ],
          ),
        ),
      );
      if (answer == null) return;
      final n = answer.trim();
      if (n.isEmpty) return;
      if (library.playlistNameTaken(n)) {
        typed = n;
        taken = true;
        continue;
      }
      final p = library.createPlaylist(n, paths: paths);
      if (p == null) {
        typed = n;
        taken = true;
        continue;
      }
      onChanged?.call();
      if (ctx.mounted) Navigator.of(ctx).pop(p);
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '${trTracks(paths.length)} ${tr('added to')} "${p.name}"',
            ),
          ),
        );
      }
      return;
    }
  }
}
