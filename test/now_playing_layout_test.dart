// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n';

const _tagTitle = 'أغنية الصباح الباكر على الطريق السريع قبل أن يزول اللون';

/// A lyric line is 38px tall in this view, so three lines is the least that
/// still reads as lyrics rather than as one floating line.
const _threeLines = 114.0;

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  Future<void> open(
    WidgetTester tester,
    Size size, {
    String? title,
    String? path,
    bool lyrics = true,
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
    if (path != null) {
      // Exactly what the app shows for a file with no title tag.
      tracks[0] = GxTrack.fromPath(path)..cover = cover;
    } else if (title != null) {
      tracks.first.title = title;
      tracks.first.artist = 'جيكسو كوارتيت';
    }
    engine.playlist.add(tracks);
    await tester.pumpWidget(
      MaterialApp(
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
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the cover leaves the lyrics three lines at 320x568', (
    tester,
  ) async {
    await open(tester, const Size(320, 568));
    final band = tester.getRect(find.byType(ListView).first);
    expect(
      band.height,
      greaterThanOrEqualTo(_threeLines),
      reason:
          'the lyrics band is ${band.height.toStringAsFixed(1)}px, under the '
          'three 38px lines this screen needs to be a lyrics screen',
    );
    final art = tester.getRect(find.byType(Image).first);
    expect(art.height, lessThan(224.0),
        reason: 'the cover was not capped against the screen height');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the cover is bounded at both ends on every size', (tester) async {
    // A size rule needs both ends asserted: a max() that overshot made a 305px
    // cover on a 280px screen and nothing objected.
    for (final size in const [Size(320, 568), Size(280, 700), Size(360, 640)]) {
      await open(tester, size);
      final art = tester.getRect(find.byType(Image).first);
      final width = size.shortestSide.clamp(160.0, 300.0) * 0.8;
      expect(art.height, lessThanOrEqualTo(width + 0.5), reason: '$size above the width term');
      expect(art.width, lessThanOrEqualTo(size.width), reason: '$size wider than the screen');
      expect(art.height, lessThanOrEqualTo(size.height - 281 - 114 + 0.5).or80(), reason: '$size above the space left');
      expect(art.height, greaterThanOrEqualTo(80.0 - 0.5), reason: '$size under the floor');
    }
  });

  testWidgets('a tall screen keeps the cover it had: the width term wins', (
    tester,
  ) async {
    // 0.8 x 280 = 224 is smaller than 0.34 x 700 = 238, so the cap must not
    // touch this layout. A cap that shrinks a correct screen is a regression
    // wearing a fix's clothes.
    await open(tester, const Size(280, 700));
    final art = tester.getRect(find.byType(Image).first);
    expect(art.height, closeTo(224.0, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long title takes two lines at 320 and stays off the edges', (
    tester,
  ) async {
    await open(tester, const Size(320, 568), title: _tagTitle);
    final title = find.text(_tagTitle);
    expect(title, findsOneWidget);
    final r = tester.getRect(title);
    final w = tester.widget<Text>(title);
    final painter = TextPainter(
      text: TextSpan(text: _tagTitle, style: w.style),
      textDirection: w.textDirection ?? TextDirection.rtl,
      maxLines: 2,
    )..layout(maxWidth: r.width);
    // Line metrics, not one glyph's height: a single Arabic letter measures
    // 20px tall while a line of this style is 29, which made an earlier
    // version of this report three lines for a two-line box.
    final metrics = painter.computeLineMetrics();
    expect(
      metrics.length,
      2,
      reason: 'the title fits on ${metrics.length} line(s) at '
          '${r.width.toStringAsFixed(1)}px',
    );
    expect(
      r.height,
      closeTo(metrics.length * metrics.first.height, 2.0),
      reason: 'the title box is ${r.height.toStringAsFixed(1)}px, not two '
          'lines of ${metrics.first.height.toStringAsFixed(1)}px',
    );
    expect(r.left, greaterThanOrEqualTo(15.0),
        reason: 'the title runs into the left edge at ${r.left}');
    expect(r.right, lessThanOrEqualTo(320.0 - 15.0),
        reason: 'the title runs into the right edge at ${r.right}');
    expect(find.byKey(const ValueKey('np-seek-slider')), findsOneWidget);
    expect(find.byTooltip(tr('Repeat')), findsOneWidget);
    // The floor that binds: with a two-line title the lyrics keep two lines.
    final band = tester.getRect(find.byType(ListView).first);
    expect(band.height, greaterThanOrEqualTo(76.0),
        reason: 'two-line title leaves the lyrics ${band.height}px, under two lines');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file name of Arabic and Latin starts where the string starts', (
    tester,
  ) async {
    // Stripping the extension off an untagged file can leave a mixed run, and
    // the Latin tail is where a reorder would show: the file name is the whole
    // title here, so its first character has to sit where the string starts.
    const path = '/demo/أغنية_blue_hour_v2.mp3';
    final shown = GxTrack.fromPath(path).title;
    expect(shown, 'أغنية_blue_hour_v2');
    await open(tester, const Size(320, 568), path: path);
    final f = find.text(shown);
    expect(f, findsOneWidget);
    final w = tester.widget<Text>(f.first);
    final dir = w.textDirection!;
    // Unconstrained: with a maxWidth every caret past the cut collapses to the
    // same edge, which hides the thing being measured.
    final painter = TextPainter(
      text: TextSpan(text: shown, style: w.style),
      textDirection: dir,
      maxLines: 1,
    )..layout();
    double x(int i) =>
        painter.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dx;
    expect(dir, TextDirection.rtl,
        reason: 'the name starts with Arabic, so the line is right to left');
    expect(x(0), greaterThan(x(1)),
        reason: 'the first character is not where the string starts: '
            'x(0)=${x(0).toStringAsFixed(1)} x(1)=${x(1).toStringAsFixed(1)}');
    expect(x(0), greaterThan(x(shown.length - 1)),
        reason: 'the string does not start on the right: '
            'x(0)=${x(0).toStringAsFixed(1)} '
            'x(last)=${x(shown.length - 1).toStringAsFixed(1)}');
    final latin = shown.indexOf('blue_hour_v2');
    expect(
      x(latin),
      lessThan(x(latin + 'blue_hour_v2'.length - 1)),
      reason: 'the Latin run inside the name reads right to left',
    );
    expect(tester.takeException(), isNull);
  });
}

extension _Or80 on double {
  /// The floor wins over the space left on a very short screen.
  double or80() => this < 80.0 ? 80.0 : this;
}
