import 'package:flutter/material.dart';

import '../core/library.dart';
import '../core/saved_playlist.dart';
import '../core/strings.dart';
import 'bidi_text.dart';
import 'theme.dart';

/// Icon and label for the computed lists, shared by the player and the library.
IconData smartIcon(GxSmart s) => switch (s) {
  GxSmart.favorites => Icons.favorite,
  GxSmart.recentlyPlayed => Icons.history,
  GxSmart.mostPlayed => Icons.trending_up,
  GxSmart.recentlyAdded => Icons.fiber_new,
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
    return showGxSheet<GxSavedPlaylist>(
      context: context,
      palette: palette,
      isScrollControlled: true,
      backgroundColor: palette.windowBg,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final list = library.playlistsByName();
          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.55,
              builder: (_, scroll) => ListView(
                controller: scroll,
                children: [
                  ListTile(
                    title: Text(
                      tr('Add to playlist'),
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: selectOnly
                        ? null
                        : Text(
                            '${paths.length} ${tr(paths.length == 1 ? 'track' : 'tracks')}',
                            style: TextStyle(
                              color: palette.text.withValues(alpha: 0.6),
                              fontSize: 12,
                            ),
                          ),
                  ),
                  for (final p in list)
                    ListTile(
                      key: ValueKey('pick-${p.id}'),
                      dense: true,
                      leading: Icon(Icons.queue_music, color: palette.accent),
                      title: UserText(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.text),
                      ),
                      subtitle: Text(
                        trTracks(p.length),
                        style: TextStyle(
                          color: palette.text.withValues(alpha: 0.6),
                          fontSize: 12,
                        ),
                      ),
                      onTap: () {
                        if (selectOnly) {
                          Navigator.of(ctx).pop(p);
                          return;
                        }
                        final n = library.addToPlaylist(p.id, paths);
                        onChanged?.call();
                        Navigator.of(ctx).pop(p);
                        // Say where they went: the sheet closes on the same
                        // tap, so the destination would otherwise vanish.
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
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
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('pick-new'),
                    dense: true,
                    leading: Icon(Icons.add, color: palette.text),
                    title: Text(
                      tr('New playlist'),
                      style: TextStyle(color: palette.text),
                    ),
                    onTap: () async {
                      final ctl = TextEditingController();
                      final name = await showGxDialog<String>(
                        context: ctx,
                        palette: palette,
                        builder: (d) => GxDialogFrame(
                          palette: palette,
                          title: Text(tr('New playlist')),
                          body: TextField(
                            controller: ctl,
                            autofocus: true,
                            decoration: InputDecoration(hintText: tr('Name')),
                            onSubmitted: (v) => Navigator.of(d).pop(v),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(d).pop(),
                              child: Text(tr('Cancel')),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(d).pop(ctl.text),
                              child: Text(tr('Save')),
                            ),
                          ],
                        ),
                      );
                      final n = name?.trim();
                      if (n == null || n.isEmpty) return;
                      final p = library.createPlaylist(n, paths: paths);
                      if (p == null) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(tr('That name is already used')),
                            ),
                          );
                        }
                        return;
                      }
                      onChanged?.call();
                      if (ctx.mounted) Navigator.of(ctx).pop(p);
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(
                          content: Text(
                            '${trTracks(paths.length)} ${tr('added to')} "${p.name}"',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
