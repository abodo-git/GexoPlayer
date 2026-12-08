import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';
import 'theme.dart';

/// The keyboard cheat sheet: one place that lists what the player listens for.
class GxShortcutsSheet {
  /// Rows are (keys, what it does). A key is not copy: it has one name, the
  /// one printed on the keyboard, and it is never translated. Only the second
  /// column goes through the catalogue.
  // l10n-exempt: the names of physical keys, the same in every language
  static const rows = <List<String>>[
    ['Space', 'Play or pause'],
    ['N / P', 'Next / previous track'],
    ['Left / Right', 'Seek 5 seconds'],
    ['Shift + Left / Right', 'Seek 30 seconds'],
    ['Up / Down', 'Volume up / down'],
    ['Ctrl + Up / Down', 'Move the playing track in the queue'],
    ['Delete', 'Remove the playing track from the queue'],
    ['Ctrl + Up / Down', 'Move that track in the playlist editor'],
    ['Delete', 'Remove that track from the playlist'],
    ['M', 'Mute'],
    ['S', 'Shuffle'],
    ['R', 'Repeat off / all / one'],
    ['Ctrl + F  or  /', 'Search the queue'],
    ['Esc', 'Close the search'],
    ['Media keys', 'Play, pause, next, previous, stop'],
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
              for (final r in rows)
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
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
