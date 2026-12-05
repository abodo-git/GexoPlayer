import 'package:flutter/material.dart';

import '../core/strings.dart';
import 'theme.dart';

/// The keyboard cheat sheet: one place that lists what the player listens for.
class GxShortcutsSheet {
  /// Rows are (keys, what it does). Keys are literal, not translated.
  static const rows = <List<String>>[
    ['Space', 'Play or pause'],
    ['N / P', 'Next / previous track'],
    ['Left / Right', 'Seek 5 seconds'],
    ['Shift + Left / Right', 'Seek 30 seconds'],
    ['Up / Down', 'Volume up / down'],
    ['Ctrl + Up / Down', 'Move the playing track in the queue'],
    ['Delete', 'Remove the playing track from the queue'],
    ['Tap a row, Ctrl + Up / Down', 'Move that track in the playlist editor'],
    ['Tap a row, Delete', 'Remove that track from the playlist'],
    ['M', 'Mute'],
    ['S', 'Shuffle'],
    ['R', 'Repeat off / all / one'],
    ['Ctrl + F  or  /', 'Search the queue'],
    ['Esc', 'Close the search'],
    ['Media keys', 'Play, pause, next, previous, stop'],
  ];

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
                        width: 140,
                        child: Text(
                          r[0],
                          style: TextStyle(
                            color: palette.accent,
                            fontSize: 12,
                            fontFamily: 'monospace',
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
