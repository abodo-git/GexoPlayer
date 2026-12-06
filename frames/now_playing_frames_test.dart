// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/session_controls.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// The now playing screen, which had widget tests but no frame measurement.
///
/// What it has to answer at the narrowest phone widths, in Arabic: how much
/// room the lyrics get (the cover is 80% of the shortest side and took 256 of a
/// 568-high screen, which left one line of a song), how a long title is cut,
/// and whether the transport the screen draws agrees with the control order the
/// media session publishes, since the notification's compact indices name
/// positions in that list.
const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n';

/// A long Arabic title from a tag: the app shows a tag as it is.
const _tagTitle = 'أغنية الصباح الباكر على الطريق السريع قبل أن يزول اللون';

/// A track with no title tag keeps its file name, and GxTrack.fromPath strips
/// the extension, so this is exactly what the app shows for an untagged file.
const _untagged = '/demo/blue_hour_final_v2_remastered_2026.mp3';

/// An untagged file whose name mixes Arabic and Latin: stripping the extension
/// leaves a mixed run, and the Latin tail is where a reorder would show.
const _untaggedMixed = '/demo/أغنية_blue_hour_v2.mp3';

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
    String? title,
    bool untagged = false,
    bool untaggedMixed = false,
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
    if (untagged) {
      tracks[0] = GxTrack.fromPath(_untagged)..cover = cover;
    } else if (untaggedMixed) {
      tracks[0] = GxTrack.fromPath(_untaggedMixed)..cover = cover;
    } else if (title != null) {
      tracks.first.title = title;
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

  /// The cover, and the room it leaves the lyrics.
  void coverAndBand(String label, WidgetTester tester, Size size) {
    if (find.byType(Image).evaluate().isNotEmpty) {
      final r = tester.getRect(find.byType(Image).first);
      debugPrint(
        'INK cover @$label: h=${r.height.toStringAsFixed(1)} '
        'w=${r.width.toStringAsFixed(1)} ofScreen=${size.width}x${size.height}',
      );
    } else {
      debugPrint('INK cover @$label: absent');
    }
    final lyr = find.byType(ListView);
    if (lyr.evaluate().isNotEmpty) {
      final r = tester.getRect(lyr.first);
      debugPrint(
        'INK lyrics-band @$label: top=${r.top.toStringAsFixed(1)} '
        'bottom=${r.bottom.toStringAsFixed(1)} '
        'h=${r.height.toStringAsFixed(1)} '
        'lines=${(r.height / 38).toStringAsFixed(2)}',
      );
    } else {
      debugPrint('INK lyrics-band @$label: no lyrics view');
    }
  }

  /// How many lines the title takes, against one line of the same style.
  void titleLines(String label, WidgetTester tester, Size size, String text) {
    final f = find.text(text);
    if (f.evaluate().isEmpty) {
      debugPrint('INK title @$label: absent');
      return;
    }
    final r = tester.getRect(f.first);
    final w = tester.widget<Text>(f.first);
    final style = w.style ?? const TextStyle();
    final dir = w.textDirection ?? TextDirection.rtl;
    // Line metrics, not one glyph's height: a single Arabic letter measures
    // 20px tall while a line of this style is 29, which reported three lines
    // for a two-line box.
    final lines = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: dir,
      maxLines: w.maxLines,
    )..layout(maxWidth: r.width);
    // Unconstrained on purpose: a painter given a maxWidth reports that width
    // back once the text overflows, which hid the cut the first time.
    final natural = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: dir,
      maxLines: 1,
    )..layout();
    final metrics = lines.computeLineMetrics();
    debugPrint(
      'INK title @$label: maxLines=${w.maxLines} dir=$dir '
      'box=${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)} '
      'left=${r.left.toStringAsFixed(1)} right=${r.right.toStringAsFixed(1)} '
      'screenW=${size.width.toStringAsFixed(1)} '
      'lines=${metrics.length} '
      'lineH=${metrics.isEmpty ? 0 : metrics.first.height.toStringAsFixed(1)} '
      'naturalW=${natural.width.toStringAsFixed(1)} '
      'overflowsOneLine=${natural.width > r.width}',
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
    final onScreen = [...session]
      ..sort((a, b) => (drawn[a] ?? 0).compareTo(drawn[b] ?? 0));
    debugPrint(
      'INK control-order @$label: session=${session.join(",")} '
      'screen=${onScreen.join(",")} '
      'agree=${session.join(",") == onScreen.join(",")} '
      'xs=${[for (final n in onScreen) "$n:${(drawn[n] ?? -1).toStringAsFixed(1)}"].join(" ")}',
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
      coverAndBand(label, tester, size);
      box('title @$label', tester, find.text('Blue Hour'), size);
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
      coverAndBand(label, tester, size);
      box('title @$label', tester, find.text('Blue Hour'), size);
      titleLines(label, tester, size, 'Blue Hour');
      box('next-line @$label', tester,
          find.byKey(const ValueKey('np-next-line')), size);
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport @$label', tester, find.byTooltip(tr('Repeat')), size);
      controlOrder(label, tester);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_queue_${label}_ar.png');
      }
    });

    testWidgets('FRAME a long Arabic tag title at $label', (tester) async {
      final key = await open(
        tester,
        size,
        queue: true,
        lyrics: true,
        title: _tagTitle,
      );
      debugPrint('FRAME screen @$label: ${size.width}x${size.height}');
      coverAndBand(label, tester, size);
      titleLines(label, tester, size, _tagTitle);
      box('artist @$label', tester, find.textContaining('جيكسو'), size);
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport @$label', tester, find.byTooltip(tr('Repeat')), size);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_tagtitle_${label}_ar.png');
      }
    });

    testWidgets('FRAME an untagged name with Arabic and Latin at $label', (
    tester,
  ) async {
    final key = await open(
      tester,
      size,
      queue: true,
      lyrics: true,
      untaggedMixed: true,
    );
    final shown = GxTrack.fromPath(_untaggedMixed).title;
    titleLines(label, tester, size, shown);
    debugPrint('FRAME untagged-mixed @$label: "$shown"');
    box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
        size);
    debugPrint('FRAME exception @$label: ${tester.takeException()}');
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/np_mixedname_${label}_ar.png');
    }
  });

  testWidgets('FRAME an untagged track named by its file at $label', (
      tester,
    ) async {
      final key = await open(
        tester,
        size,
        queue: true,
        lyrics: true,
        untagged: true,
      );
      debugPrint('FRAME screen @$label: ${size.width}x${size.height}');
      final shown = GxTrack.fromPath(_untagged).title;
      titleLines(label, tester, size, shown);
      debugPrint('FRAME untagged-title @$label: "$shown"');
      box('seek @$label', tester, find.byKey(const ValueKey('np-seek-slider')),
          size);
      box('transport @$label', tester, find.byTooltip(tr('Repeat')), size);
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/np_untagged_${label}_ar.png');
      }
    });
  }
}
