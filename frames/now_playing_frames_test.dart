// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/session_controls.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// The now playing screen, which is the screen someone looks at while
/// listening and which had widget tests but no frame measurement.
///
/// Two questions it has to answer at the narrowest phone widths, in Arabic:
/// does everything a listener needs stay on the screen (the cover is 80% of
/// the shortest side, so on a 568-high screen it can crowd out the lyrics),
/// and does the transport the screen draws agree with the control order the
/// media session publishes, since the notification's compact indices name
/// positions in that list.
const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n';

/// Arabic first, so the title is laid out right to left, with the file name
/// last: the end of the string is the part that identifies the file, and it is
/// the part an ellipsis eats.
const _mixedTitle =
    'أغنية الصباح الباكر على الطريق السريع blue_hour_final_v2.mp3';
const _fileName = 'blue_hour_final_v2.mp3';

/// How many characters of [s] fit one line at [maxW], which is the prefix that
/// survives a single-line ellipsis in a right-to-left layout.
int _visibleChars(
  String s,
  TextStyle style,
  TextDirection dir,
  double maxW,
) {
  // Measured unconstrained: a painter that is given maxW reports maxW as its
  // width once the text overflows, so the first version of this said all 60
  // characters fitted when 22 of them were being cut.
  var lo = 0;
  var hi = s.length;
  while (lo < hi) {
    final mid = (lo + hi + 1) ~/ 2;
    final p = TextPainter(
      text: TextSpan(text: s.substring(0, mid), style: style),
      textDirection: dir,
      maxLines: 1,
    )..layout();
    if (p.width <= maxW) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  Future<GlobalKey> open(
    WidgetTester tester,
    Size size, {
    required bool queue,
    required bool lyrics,
    bool mixed = false,
  }) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    final tracks = demoTracks(cover: cover);
    if (mixed) {
      tracks.first.title = _mixedTitle;
      tracks.first.artist = 'جيكسو كوارتيت';
      tracks.first.album = 'ألبوم تجريبي طويل الاسم';
    }
    engine.playlist.add(queue ? tracks : [tracks.first]);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: NowPlayingPage(
            engine: engine,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 65)),
            duration: ValueNotifier(const Duration(minutes: 3, seconds: 41)),
            palette: modernPalette,
            lyricsLoader: (_) async => lyrics ? GxLyrics.parse(_lrc) : null,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    return key;
  }

  /// The play/pause button, whichever state it is in.
  Finder playPauseFinder() => find.byWidgetPredicate(
    (w) =>
        w is IconButton &&
        (w.tooltip == tr('Play') || w.tooltip == tr('Pause')),
  );

  /// Where a finder sits, and whether the screen still contains it.
  void box(String label, WidgetTester tester, Finder f, Size size) {
    if (f.evaluate().isEmpty) {
      debugPrint('FRAME $label: absent');
      return;
    }
    final r = tester.getRect(f.first);
    final onScreen = r.top >= -0.5 && r.bottom <= size.height + 0.5;
    debugPrint(
      'FRAME $label: top=${r.top.toStringAsFixed(1)} '
      'bottom=${r.bottom.toStringAsFixed(1)} '
      'h=${r.height.toStringAsFixed(1)} '
      'w=${r.width.toStringAsFixed(1)} onScreen=$onScreen',
    );
  }

  /// The order the screen draws the transport in, against the order the media
  /// session publishes. Both are read, neither is restated here: the session's
  /// list comes from sessionPlaybackState, the screen's from where the buttons
  /// actually are. The compact indices name positions in the session's list, so
  /// a screen that drew a different order would put the notification's skip
  /// buttons on the wrong controls.
  void controlOrder(String label, WidgetTester tester) {
    final state = sessionPlaybackState(
      hasTrack: true,
      playing: true,
      position: const Duration(seconds: 65),
      speed: 1.0,
      canNext: true,
      canPrevious: true,
    );
    // The play/pause button carries whichever tooltip matches the engine's
    // state, so both labels are accepted: what is compared is the order, not
    // which of the two it happens to be showing.
    const screenName = <String, List<String>>{
      'skipToPrevious': ['Previous'],
      'pause': ['Pause', 'Play'],
      'play': ['Play'],
      'skipToNext': ['Next'],
    };
    final session = <String>[
      for (final c in state.controls)
        if (screenName.containsKey(c.action.name)) c.action.name,
    ];
    final drawn = <String, double>{};
    for (final name in session) {
      for (final label in screenName[name]!) {
        final f = find.byTooltip(tr(label));
        if (f.evaluate().isEmpty) continue;
        drawn[name] = tester.getCenter(f.first).dx;
        break;
      }
    }
    final onScreen = [...session]..sort((a, b) => (drawn[a] ?? 0).compareTo(drawn[b] ?? 0));
    debugPrint(
      'INK control-order @$label: session=${session.join(",")} '
      'screen=${onScreen.join(",")} '
      'agree=${session.join(",") == onScreen.join(",")} '
      'xs=${[for (final n in onScreen) "$n:${(drawn[n] ?? -1).toStringAsFixed(1)}"].join(" ")}',
    );
  }

  /// The title at one line: how much of it survives, and whether the file name
  /// inside it kept its own left-to-right order.
  void titleLine(String label, WidgetTester tester, Size size) {
    final f = find.text(_mixedTitle);
    if (f.evaluate().isEmpty) {
      debugPrint('INK title @$label: absent');
      return;
    }
    final w = tester.widget<Text>(f.first);
    final style = w.style ?? const TextStyle();
    final dir = w.textDirection ?? TextDirection.rtl;
    final maxW = size.width;
    // Unconstrained, so the carets are real: with a maxWidth the painter
    // collapses every caret past the cut to the same edge.
    final painter = TextPainter(
      text: TextSpan(text: _mixedTitle, style: style),
      textDirection: dir,
      maxLines: 1,
    )..layout();
    final start = _mixedTitle.indexOf(_fileName);
    final firstChar = painter.getOffsetForCaret(
      TextPosition(offset: start),
      Rect.zero,
    );
    final lastChar = painter.getOffsetForCaret(
      TextPosition(offset: start + _fileName.length - 1),
      Rect.zero,
    );
    final fits = _visibleChars(_mixedTitle, style, dir, maxW);
    debugPrint(
      'INK title @$label: maxLines=${w.maxLines} dir=$dir '
      'natural=${painter.width.toStringAsFixed(1)} '
      'maxW=${maxW.toStringAsFixed(1)} '
      'overflows=${painter.width > maxW} '
      'chars=${_mixedTitle.length} visibleChars=$fits '
      'fileStartsAt=$start fileStartVisible=${start < fits} '
      'fileStartX=${firstChar.dx.toStringAsFixed(1)} '
      'fileEndX=${lastChar.dx.toStringAsFixed(1)} '
      'fileReadsLtr=${firstChar.dx < lastChar.dx}',
    );
  }

  for (final entry in const <String, Size>{
    '320x568': Size(320, 568),
    '280x700': Size(280, 700),
  }.entries) {
    final label = entry.key;
    final size = entry.value;

    testWidgets('FRAME one track, no lyrics at $label', (tester) async {
      final key = await open(tester, size, queue: false, lyrics: false);
      debugPrint('FRAME screen @$label: ${size.width}x${size.height}');
      box('cover @$label', tester, find.byIcon(Icons.music_note), size);
      box('title @$label', tester, find.text('Blue Hour'), size);
      box('artist @$label', tester, find.textContaining('Gexo Quartet'), size);
      box(
        'no-lyrics @$label',
        tester,
        find.text(tr('No lyrics found\n(add a .lrc file next to the track)')),
        size,
      );
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport-play @$label', tester, playPauseFinder(), size);
      controlOrder(label, tester);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_single_${label}_ar.png');
      }
    });

    testWidgets('FRAME a queue with lyrics at $label', (tester) async {
      final key = await open(tester, size, queue: true, lyrics: true);
      debugPrint('FRAME screen @$label: ${size.width}x${size.height}');
      box('cover @$label', tester, find.byIcon(Icons.music_note), size);
      box('title @$label', tester, find.text('Blue Hour'), size);
      box('next-line @$label', tester,
          find.byKey(const ValueKey('np-next-line')), size);
      // The lyrics area is what the cover and the fixed rows leave behind: a
      // synced line is 17px tall, so anything under about 20 shows a clipped
      // line and the screen stops being a lyrics screen.
      final lyr = find.textContaining('Streetlights');
      box('lyrics-first @$label', tester, lyr, size);
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport @$label', tester, find.byTooltip(tr('Repeat')), size);
      controlOrder(label, tester);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_queue_${label}_ar.png');
      }
    });

    testWidgets('FRAME a mixed Arabic title with a file name at $label', (
      tester,
    ) async {
      final key = await open(
        tester,
        size,
        queue: true,
        lyrics: true,
        mixed: true,
      );
      debugPrint('FRAME screen @$label: ${size.width}x${size.height}');
      titleLine(label, tester, size);
      box('title-box @$label', tester, find.text(_mixedTitle), size);
      box('artist @$label', tester, find.textContaining('جيكسو'), size);
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport @$label', tester, find.byTooltip(tr('Repeat')), size);
      controlOrder(label, tester);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_mixed_${label}_ar.png');
      }
    });
  }
}
