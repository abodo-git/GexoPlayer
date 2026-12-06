// ignore_for_file: deprecated_member_use
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// The cover rule, restated here as the numbers it is built from, so the test
/// fails if the page's copy of them drifts.
const _fixedRows = 281.0;
const _lyricsRoom = 114.0;
const _floor = 80.0;

/// The cover this screen should show at [size]: the smaller of the width term
/// and the space left after the fixed rows and three lyric lines, then the
/// floor. One expression, because the rule has two ends and a max() that
/// overshot once made a 305px cover on a 280px screen.
double expectedCover(Size size) {
  final widthTerm = size.shortestSide.clamp(160.0, 300.0) * 0.8;
  final room = size.height - _fixedRows - _lyricsRoom;
  return math.max(_floor, math.min(widthTerm, room));
}

/// Lines the paragraph actually laid out, from its own layout rather than from
/// a TextPainter built in the test: a painter here does not use the loaded
/// test font, so its widths and line heights belong to a different font.
int renderedLines(WidgetTester tester, Finder f) {
  final para = tester.renderObject<RenderParagraph>(f.first);
  final text = (para.text as TextSpan).toPlainText();
  final boxes = para.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return {for (final b in boxes) b.top.roundToDouble()}.length;
}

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

  Rect coverRect(WidgetTester tester) =>
      tester.getRect(find.byType(Image).first);

  Rect bandRect(WidgetTester tester) =>
      tester.getRect(find.byType(ListView).first);

  testWidgets('the cover leaves the lyrics three lines at 320x568', (
    tester,
  ) async {
    await open(tester, const Size(320, 568));
    final band = bandRect(tester);
    expect(
      band.height,
      greaterThanOrEqualTo(_lyricsRoom),
      reason:
          'the lyrics band is ${band.height.toStringAsFixed(1)}px, under the '
          'three 38px lines this screen needs to be a lyrics screen',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tall screen keeps the cover it had: the width term wins', (
    tester,
  ) async {
    await open(tester, const Size(280, 700));
    // 0.8 x 280 = 224 is smaller than the 305 the height leaves, so the cap
    // must not touch this layout. A cap that shrinks a correct screen is a
    // regression wearing a fix's clothes.
    expect(coverRect(tester).height, closeTo(224.0, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the cover is the size the rule says, at both ends', (
    tester,
  ) async {
    // Both ends, because a max() that overshot made a cover 305 tall and 305
    // wide on a 280-wide screen and nothing objected.
    for (final size in const [Size(320, 568), Size(280, 700), Size(360, 640)]) {
      await open(tester, size);
      final art = coverRect(tester);
      expect(
        art.height,
        closeTo(expectedCover(size), 0.5),
        reason: 'cover at $size is not the rule\'s value',
      );
      expect(
        art.width,
        lessThanOrEqualTo(size.width),
        reason: 'the cover at $size is wider than the screen',
      );
      expect(
        art.height,
        lessThanOrEqualTo(
          size.shortestSide.clamp(160.0, 300.0) * 0.8 + 0.5,
        ),
        reason: 'the cover at $size is above the width term',
      );
      expect(
        art.height,
        greaterThanOrEqualTo(_floor - 0.5),
        reason: 'the cover at $size is under the floor',
      );
    }
  });

  testWidgets('a long title takes two lines at 320 and stays off the edges', (
    tester,
  ) async {
    // One line of this style, measured on the same widget: the app's own
    // layout, not a painter built in the test with the wrong font.
    await open(tester, const Size(320, 568));
    final oneLine = tester.getRect(find.text('Blue Hour')).height;
    expect(renderedLines(tester, find.text('Blue Hour')), 1);

    await open(tester, const Size(320, 568), title: _tagTitle);
    final title = find.text(_tagTitle);
    expect(title, findsOneWidget);
    final r = tester.getRect(title);
    expect(
      renderedLines(tester, title),
      2,
      reason: 'the long title did not lay out on two lines',
    );
    expect(
      r.height,
      closeTo(2 * oneLine, 2.0),
      reason: 'the title box is ${r.height.toStringAsFixed(1)}px, not two '
          'lines of ${oneLine.toStringAsFixed(1)}px',
    );
    expect(r.left, greaterThanOrEqualTo(15.0),
        reason: 'the title runs into the left edge at ${r.left}');
    expect(r.right, lessThanOrEqualTo(320.0 - 15.0),
        reason: 'the title runs into the right edge at ${r.right}');
    // Two lines must not cost the seek or the transport their place.
    expect(find.byKey(const ValueKey('np-seek-slider')), findsOneWidget);
    expect(find.byTooltip(tr('Repeat')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lyrics keep two lines under a two-line title', (
    tester,
  ) async {
    // The floor that binds: three lines is the target with a one-line title,
    // two is the floor with a two-line one, and this is the case that tests it.
    await open(tester, const Size(320, 568), title: _tagTitle);
    final band = bandRect(tester);
    expect(
      band.height,
      greaterThanOrEqualTo(76.0),
      reason: 'a two-line title leaves the lyrics '
          '${band.height.toStringAsFixed(1)}px, under two 38px lines',
    );
    // And the room came from the lyrics, not from the cover or the controls.
    expect(coverRect(tester).height, closeTo(expectedCover(const Size(320, 568)), 0.5));
    expect(find.byTooltip(tr('Repeat')), findsOneWidget);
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
    // same edge, which hides the thing being measured. Only relative positions
    // are compared here, so the font's metrics do not matter.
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
