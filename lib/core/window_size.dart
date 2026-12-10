import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_log.dart';
import 'atomic_file.dart';

/// The smallest window the app is usable in: the transport, the seek bar and
/// the queue toggle fit, and nothing is clipped.
const Size gxMinWindow = Size(360, 480);

/// The largest size a restore will take when there is no display to ask. A
/// saved size comes from a file a person can edit, so it is a claim, not a
/// fact - but this constant is only the answer when nothing better is known.
/// On a display that can be asked, the display is the bound: a 5K monitor must
/// not have a window shrunk to a number chosen for a corrupted file.
const Size gxMaxWindow = Size(3840, 2160);

/// The size to open at, given what was saved and what the display can show.
///
/// A size saved on a large monitor must not open off the edge of a laptop
/// screen, and a window dragged down to a sliver must not open unusable. Both
/// are one clamp: what was saved, held between [gxMinWindow] and the display.
/// Null means nothing usable was saved, which is the app's own default size
/// rather than a guess.
Size? restoreWindowSize({
  double? width,
  double? height,
  Size? display,
  Size floor = gxMinWindow,
  Size ceiling = gxMaxWindow,
}) {
  if (width == null || height == null) return null;
  if (!width.isFinite || !height.isFinite) return null;
  if (width <= 0 || height <= 0) return null;
  final top = display ?? ceiling;
  // A display smaller than the floor would give clamp an empty range, and
  // clamp throws on one; the floor wins, and the window is what it is.
  final w = width.clamp(floor.width, math.max(floor.width, top.width)).toDouble();
  final h =
      height.clamp(floor.height, math.max(floor.height, top.height)).toDouble();
  return Size(w, h);
}

/// Where the window size is kept: two keys in a small file beside the player
/// state, so a window that opens the wrong shape is one file to delete.
class GxWindowSizeStore {
  const GxWindowSizeStore(this.file);

  final File file;

  static const String fileName = 'gexoplayer_window.json';

  /// The store in the app's support directory.
  static Future<GxWindowSizeStore> appDefault() async {
    final dir = await getApplicationSupportDirectory();
    return GxWindowSizeStore(File(p.join(dir.path, fileName)));
  }

  /// What was saved, or null when there is nothing usable.
  ///
  /// A missing file is the first launch and says nothing. A file that is there
  /// and unreadable is damage, and it writes a line: the window then opens at
  /// the default, which is right, but "my window forgot its size" has an answer
  /// in the log instead of being a mystery.
  Future<Size?> read() async {
    try {
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map<String, dynamic>) {
    // write() is the log; it swallows its own failure.
        unawaited(
          GxAppLog.write('WINDOW size file is not an object, opening at the '
              'default: ${file.path}'),
        );
        return null;
      }
      final w = raw['width'];
      final h = raw['height'];
      if (w is! num || h is! num) {
    // write() is the log; it swallows its own failure.
        unawaited(
          GxAppLog.write('WINDOW size file has no usable size, opening at the '
              'default: ${file.path}'),
        );
        return null;
      }
      return Size(w.toDouble(), h.toDouble());
    } catch (e) {
    // write() is the log; it swallows its own failure.
      unawaited(
        GxAppLog.write('WINDOW size could not be read, opening at the default: '
            '$e'),
      );
      return null;
    }
  }

  Future<void> write(Size size) async {
    try {
      await writeAtomic(
        file,
        jsonEncode({'width': size.width, 'height': size.height}),
      );
    } catch (e) {
    // write() is the log; it swallows its own failure.
      unawaited(
        GxAppLog.write('WINDOW size not saved, the next launch opens at the '
            'last size that landed: $e'),
      );
    }
  }
}
