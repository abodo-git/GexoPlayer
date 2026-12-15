import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';
import 'theme.dart';

/// The keyboard cheat sheet: one place that lists what the player listens for.
class GxShortcutsSheet {
  /// Rows are (keys, what it does). A key is not copy: it has one name, the
  /// one printed on the keyboard, and it is never translated. Only the second
  /// column goes through the catalogue.
  // l10n-exempt: the names of physical keys, the same in every language
  //
  // Grouped by where the keys act, because two of them act in two places: the
  // sheet listed "Ctrl + Up / Down" and "Delete" twice, once for the queue and
  // once for the playlist editor, in one flat column. A sheet of shortcuts is
  // meant to answer in one reading; a reader who has to work out which list a
  // row is about is reading the line twice.
  static const queueRows = <List<String>>[
    ['Space', 'Play or pause'],
    ['N / P', 'Next / previous track'],
    ['Left / Right', 'Seek 5 seconds'],
    ['Shift + Left / Right', 'Seek 30 seconds'],
    ['Up / Down', 'Volume up / down'],
    ['M', 'Mute'],
    ['S', 'Shuffle'],
    ['R', 'Repeat off / all / one'],
    ['Ctrl + F  or  /', 'Search the queue'],
    ['Esc', 'Close the search'],
    ['Media keys', 'Play, pause, next, previous, stop'],
    ['Ctrl + Up / Down', 'Move the playing track'],
    ['Delete', 'Remove the playing track'],
  ];

  static const editorRows = <List<String>>[
    ['Ctrl + Up / Down', 'Move that track'],
    ['Delete', 'Remove that track'],
  ];

  /// Headings and their rows, in the order the sheet draws them.
  static const sections = <List<Object>>[
    ['In the queue', queueRows],
    ['In the playlist editor', editorRows],
  ];

  /// Every row, in the order the sheet draws them. The catalogue test reads
  /// this, so a row cannot be added without its translation being checked.
  static List<List<String>> get rows => [
    for (final s in sections) ...(s[1] as List<List<String>>),
  ];

  /// How a key is drawn: one unbreakable, left-to-right run. Shared with the
  /// tests so they look for what the sheet actually paints.
  static String keyLabel(String key) =>
      '\u2066${key.replaceAll(' ', '\u00A0')}\u2069';

  static Future<void> show(BuildContext context, GxPalette palette) {
    return showGxSheet<void>(
      context: context,
      palette: palette,
      isScrollControlled: true,
      backgroundColor: palette.windowBg,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (_, scroll) => ListView(
            controller: scroll,
            children: [
              ListTile(
                title: Text(
                  tr('Keyboard shortcuts'),
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              for (final section in sections) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    tr(section[0] as String),
                    style: TextStyle(
                      color: palette.text.withValues(alpha: 0.7),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                for (final r in (section[1] as List<List<String>>))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 148,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            // A chord is one token. Left to wrap it breaks after
                            // the slash and strands "Right" on its own line, and
                            // left to the page's direction the neutral "/" and
                            // "or" reorder into "/ Ctrl + F or". Isolated, it
                            // stays in one piece and in its own order.
                            child: Text(
                              keyLabel(r[0]),
                              maxLines: 1,
                              softWrap: false,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                color: palette.accent,
                                fontSize: 12,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tr(r[1]),
                            style: TextStyle(color: palette.text, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
