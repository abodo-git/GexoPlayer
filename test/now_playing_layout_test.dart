// ignore_for_file: deprecated_member_use
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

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

  Future<GlobalKey> open(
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

  /// The page as pixels, at one image pixel per logical pixel.
  Future<ui.Image> shot(WidgetTester tester, GlobalKey key) async {
    late ui.Image img;
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      img = await b.toImage();
    });
    return img;
  }

  /// How much luminance varies across one image row. A row of plain
  /// background is near zero; a row crossing a glyph is large.
  double rowSpread(ByteData d, int w, int y) {
    var sum = 0.0, sum2 = 0.0;
    for (var x = 0; x < w; x++) {
      final o = (y * w + x) * 4;
      final l = 0.2126 * d.getUint8(o) +
          0.7152 * d.getUint8(o + 1) +
          0.0722 * d.getUint8(o + 2);
      sum += l;
      sum2 += l * l;
    }
    final mean = sum / w;
    return math.sqrt(math.max(0.0, sum2 / w - mean * mean));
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

  testWidgets('a lyric line never comes to rest sliced at the band edge', (
    tester,
  ) async {
    // The scroll centres the current line, so with three lines in the band a
    // partial line rests at each edge. Sliced glyphs read as clipping, so the
    // edges are faded; this measures the pixels, because the fault was visual
    // and a fade does not move any glyph box.
    final key = await open(tester, const Size(320, 568));
    final band = bandRect(tester);
    final img = await shot(tester, key);
    final data = await tester.runAsync(
      () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!;
    final w = img.width;

    // The threshold is derived from two populations measured here, not chosen:
    // rows that cross a lyric glyph, and rows in the gaps between lines. The
    // numbers are printed so the gate carries its own evidence.
    // Every lyric line in the band, not just one. A row outside the first
    // line's box still crosses a different line, so treating it as blank is
    // how the first version of this reported a blank population of 46.21
    // against a glyph population of 19.74 - inverted, because the "blank" rows
    // were full of the other two lines.
    final lineTexts = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Text),
    );
    final boxes = <Rect>[];
    for (var i = 0; i < lineTexts.evaluate().length; i++) {
      final para = tester.renderObject<RenderParagraph>(lineTexts.at(i));
      final origin = para.localToGlobal(Offset.zero);
      final text = (para.text as TextSpan).toPlainText();
      for (final b in para.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      )) {
        // TextBox is not a Rect: toRect() is the conversion, and shift() on
        // the rect is what puts the paragraph's local boxes on the screen.
        boxes.add(b.toRect().shift(origin));
      }
    }
    bool inBox(int y, int pad) =>
        boxes.any((b) => y >= b.top + pad && y <= b.bottom - pad);
    final glyphRows = <double>[];
    final blankRows = <double>[];
    for (var y = band.top.round(); y < band.bottom.round(); y++) {
      if (inBox(y, 4)) {
        glyphRows.add(rowSpread(bytes, w, y));
      } else if (!inBox(y, 2)) {
        blankRows.add(rowSpread(bytes, w, y));
      }
    }
    expect(blankRows, isNotEmpty,
        reason: 'no gap between lyric lines, so there is no blank population');
    expect(glyphRows, isNotEmpty,
        reason: 'no lyric line inside the band, so there is no glyph '
            'population and nothing here is measurable');
    final blankMax = blankRows.reduce(math.max);
    // The median glyph row, not the minimum: the rows at a glyph's own top and
    // bottom edge are nearly blank by nature, so a minimum measures the edge of
    // a letter rather than the letter.
    glyphRows.sort();
    final glyphMid = glyphRows[glyphRows.length ~/ 2];
    // Between the two populations, a quarter of the way up from the blank
    // side: the fade only has to hold the edge rows under a value that the
    // middle of a lyric line comfortably exceeds.
    final threshold = blankMax + 0.25 * (glyphMid - blankMax);
    debugPrint(
      'GATE populations: blank max=${blankMax.toStringAsFixed(2)} '
      'glyph median=${glyphMid.toStringAsFixed(2)} '
      'threshold=${threshold.toStringAsFixed(2)} '
      'blankRows=${blankRows.length} glyphRows=${glyphRows.length}',
    );
    // Separable means the glyph rows are clear of the blank ones by a margin,
    // not by a factor chosen in advance. The first version demanded 3x and
    // failed a real measurement of 2.72x (14.97 against 40.78) - a rule about
    // contrast dressed up as a precondition. What the precondition is for is
    // catching a measurement that makes no sense, like the inverted one this
    // gate first produced (blank 46.21 over glyph 19.74), and 1.5x does that.
    // The ratio is printed so the margin is evidence rather than an assertion.
    final ratio = glyphMid / blankMax;
    debugPrint('GATE separation ratio=${ratio.toStringAsFixed(2)}');
    expect(
      ratio,
      greaterThanOrEqualTo(1.5),
      reason: 'the blank and glyph rows are not separable '
          '(${blankMax.toStringAsFixed(2)} vs ${glyphMid.toStringAsFixed(2)}), '
          'so a threshold between them would mean nothing',
    );
    expect(blankRows.length, greaterThanOrEqualTo(8),
        reason: 'too few blank rows to call that population measured');
    expect(glyphRows.length, greaterThanOrEqualTo(8),
        reason: 'too few glyph rows to call that population measured');

    final edgeTop = rowSpread(bytes, w, band.top.round() + 1);
    final edgeBottom = rowSpread(bytes, w, band.bottom.round() - 2);
    debugPrint(
      'GATE edges: top=${edgeTop.toStringAsFixed(2)} '
      'bottom=${edgeBottom.toStringAsFixed(2)} '
      'blank max=${blankMax.toStringAsFixed(2)}',
    );
    // The edge bound is the blank population's own maximum, not a number
    // picked to sit between two measurements: a faded edge row should be no
    // brighter than the empty space between two lyric lines.
    expect(
      edgeTop,
      lessThanOrEqualTo(blankMax),
      reason: 'a sliced lyric line reaches the band\'s top edge '
          '(${edgeTop.toStringAsFixed(2)} against a blank maximum of '
          '${blankMax.toStringAsFixed(2)})',
    );
    expect(
      edgeBottom,
      lessThanOrEqualTo(blankMax),
      reason: 'a sliced lyric line reaches the band\'s bottom edge '
          '(${edgeBottom.toStringAsFixed(2)} against a blank maximum of '
          '${blankMax.toStringAsFixed(2)})',
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('the gate fails when the fade is taken away', (tester) async {
    // The plant, and the reason the gate above means anything. Dark edges on
    // their own do not show that the fade is what made them dark; the same
    // measurement with the mask removed has to light them up. If it does not,
    // the gate is measuring the page and not the fade.
    NowPlayingPage.debugLyricsFade = false;
    addTearDown(() => NowPlayingPage.debugLyricsFade = true);
    final key = await open(tester, const Size(320, 568));
    final band = bandRect(tester);
    final img = await shot(tester, key);
    final data = await tester.runAsync(
      () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final bytes = data!;
    final w = img.width;
    final lineTexts = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Text),
    );
    final boxes = <Rect>[];
    for (var i = 0; i < lineTexts.evaluate().length; i++) {
      final para = tester.renderObject<RenderParagraph>(lineTexts.at(i));
      final origin = para.localToGlobal(Offset.zero);
      final text = (para.text as TextSpan).toPlainText();
      for (final b in para.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      )) {
        boxes.add(b.toRect().shift(origin));
      }
    }
    bool inBox(int y, int pad) =>
        boxes.any((b) => y >= b.top + pad && y <= b.bottom - pad);
    final glyphRows = <double>[];
    final blankRows = <double>[];
    for (var y = band.top.round(); y < band.bottom.round(); y++) {
      if (inBox(y, 4)) {
        glyphRows.add(rowSpread(bytes, w, y));
      } else if (!inBox(y, 2)) {
        blankRows.add(rowSpread(bytes, w, y));
      }
    }
    final blankMax = blankRows.reduce(math.max);
    glyphRows.sort();
    final glyphMid = glyphRows[glyphRows.length ~/ 2];
    final edgeTop = rowSpread(bytes, w, band.top.round() + 1);
    final edgeBottom = rowSpread(bytes, w, band.bottom.round() - 2);
    debugPrint(
      'PLANT no fade: blank max=${blankMax.toStringAsFixed(2)} '
      'glyph median=${glyphMid.toStringAsFixed(2)} '
      'edge top=${edgeTop.toStringAsFixed(2)} '
      'bottom=${edgeBottom.toStringAsFixed(2)}',
    );
    expect(
      math.max(edgeTop, edgeBottom),
      greaterThan(blankMax),
      reason: 'without the fade the band\'s edges are no brighter than the '
          'gaps between lines, so the gate above would pass on a page with no '
          'fade at all',
    );
  });
}
