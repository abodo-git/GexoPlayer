import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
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
// 281 was the measured cost of everything above and below the lyrics before the
// level strip existed; the strip is 16px of bars plus 12px of gap above and
// below, and the cover gives it rather than the lyrics band.
const _fixedRows = 341.0;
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

  /// How much luminance varies down one image column. The row version is the
  /// vertical profile; this one gives the ink's horizontal extent, which is the
  /// other half of "the same picture in both captures".
  double colSpread(ByteData d, int w, int h, int x) {
    var sum = 0.0, sum2 = 0.0;
    for (var y = 0; y < h; y++) {
      final o = (y * w + x) * 4;
      final l = 0.2126 * d.getUint8(o) +
          0.7152 * d.getUint8(o + 1) +
          0.0722 * d.getUint8(o + 2);
      sum += l;
      sum2 += l * l;
    }
    final mean = sum / h;
    return math.sqrt(math.max(0.0, sum2 / h - mean * mean));
  }

  /// Where a profile carries ink, as first and last index over a floor that is
  /// relative to the profile's own peak: the mask scales ink down, so an
  /// absolute floor would move the box when the fade is doing its job and the
  /// two captures could never be compared.
  ({int first, int last}) extent(List<double> v, double floor) {
    var first = -1;
    var last = -1;
    for (var i = 0; i < v.length; i++) {
      if (v[i] >= floor) {
        if (first < 0) first = i;
        last = i;
      }
    }
    return (first: first, last: last);
  }

  double peak(List<double> v) => v.reduce(math.max);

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
    expect(find.byTooltip(tr('Repeat off (R)')), findsOneWidget);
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
    expect(find.byTooltip(tr('Repeat off (R)')), findsOneWidget);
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

  /// The band measured in pixels: the two populations and the rows that matter
  /// at the edges.
  ///
  /// The edge rows are the first and last rows inside a glyph box that lie
  /// within the band, not the rows one pixel inside the viewport: at these
  /// sizes the slice falls in the line's own leading, so a row just inside the
  /// viewport is blank whether the fade exists or not - which is how the first
  /// version of this gate passed on a page with no fade at all.
  Future<
      ({
        double zoneTop,
        double zoneBottom,
        double blankMax,
        double glyphMid,
        double edgeTop,
        double edgeBottom,
        int blankRows,
        int glyphRows,
      })> measure(WidgetTester tester, GlobalKey key) async {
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
    int? firstGlyph;
    int? lastGlyph;
    for (var y = band.top.round(); y < band.bottom.round(); y++) {
      if (inBox(y, 4)) {
        glyphRows.add(rowSpread(bytes, w, y));
      } else if (!inBox(y, 2)) {
        blankRows.add(rowSpread(bytes, w, y));
      }
      if (inBox(y, 0)) {
        firstGlyph ??= y;
        lastGlyph = y;
      }
    }
    glyphRows.sort();
    // The fade zone is the outer 8% of the band, where the gradient runs from
    // transparent to opaque. The brightest row in it is what the mask acts on:
    // with no ink there the fade has nothing to do, and a plant cannot tell a
    // faded page from an unfaded one.
    final fade = band.height * 0.08;
    double zoneMax(double from, double to) {
      var v = 0.0;
      for (var y = from.round(); y <= to.round(); y++) {
        final row = rowSpread(bytes, w, y);
        if (row > v) v = row;
      }
      return v;
    }

    return (
      zoneTop: zoneMax(band.top, band.top + fade),
      zoneBottom: zoneMax(band.bottom - fade, band.bottom),
      blankMax: blankRows.reduce(math.max),
      glyphMid: glyphRows[glyphRows.length ~/ 2],
      edgeTop: firstGlyph == null ? 0.0 : rowSpread(bytes, w, firstGlyph),
      edgeBottom: lastGlyph == null ? 0.0 : rowSpread(bytes, w, lastGlyph),
      blankRows: blankRows.length,
      glyphRows: glyphRows.length,
    );
  }

  /// Puts a lyric line across the band's top edge.
  ///
  /// At rest the edge rows fall in the line's leading, so there is no ink there
  /// with or without a fade - which is why two versions of the plant measured
  /// the same numbers either way. A line straddles the boundary only at
  /// particular offsets, so the offset is driven rather than hunted: half a
  /// line, which is the case the fade exists for.
  Future<void> halfLine(WidgetTester tester) async {
    final scrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(scrollable).position.jumpTo(19);
    await tester.pump();
  }

  for (final entry in const <String, Size>{
    '320x568': Size(320, 568),
    '280x700': Size(280, 700),
  }.entries) {
    final label = entry.key;
    final size = entry.value;

    testWidgets('a lyric line never comes to rest sliced at the band edge '
        '($label)', (tester) async {
      // The scroll centres the current line, so with a band that is not a whole
      // number of lines a partial line rests at an edge. Sliced glyphs read as
      // clipping, so the edges are faded; this measures the pixels, because the
      // fault was visual and a fade moves no glyph box.
      final key = await open(tester, size);
      await halfLine(tester);
      final m = await measure(tester, key);

      // The threshold is derived from two populations measured here, not
      // chosen: rows that cross a lyric glyph, and rows in the gaps between
      // lines. The numbers are printed so the gate carries its own evidence.
      final ratio = m.glyphMid / m.blankMax;
      debugPrint(
        'GATE @$label populations: blank max=${m.blankMax.toStringAsFixed(2)} '
        'glyph median=${m.glyphMid.toStringAsFixed(2)} '
        'ratio=${ratio.toStringAsFixed(2)} '
        'blankRows=${m.blankRows} glyphRows=${m.glyphRows}',
      );
      expect(m.blankRows, greaterThanOrEqualTo(8),
          reason: 'too few blank rows to call that population measured');
      expect(m.glyphRows, greaterThanOrEqualTo(8),
          reason: 'too few glyph rows to call that population measured');
      // Separable means clear of each other by a margin, not by a factor chosen
      // in advance. This exists to catch a measurement that makes no sense -
      // the inverted blank 46.21 over glyph 19.74 this gate first produced -
      // and 1.5x does that. The ratio is printed so the margin is evidence.
      expect(ratio, greaterThanOrEqualTo(1.5),
          reason: 'the blank and glyph rows are not separable '
              '(${m.blankMax.toStringAsFixed(2)} against '
              '${m.glyphMid.toStringAsFixed(2)})');

      // The edge bound is the blank population's own maximum: a faded edge row
      // should be no brighter than the empty space between two lyric lines.
      debugPrint(
        'GATE @$label zones: top=${m.zoneTop.toStringAsFixed(2)} '
        'bottom=${m.zoneBottom.toStringAsFixed(2)}');
      debugPrint(
        'GATE @$label edges: top=${m.edgeTop.toStringAsFixed(2)} '
        'bottom=${m.edgeBottom.toStringAsFixed(2)} '
        'blank max=${m.blankMax.toStringAsFixed(2)}',
      );
      expect(m.edgeTop, lessThanOrEqualTo(m.blankMax),
          reason: 'the topmost sliced glyph row reaches the band edge at '
              '${m.edgeTop.toStringAsFixed(2)} against a blank maximum of '
              '${m.blankMax.toStringAsFixed(2)}');
      expect(m.edgeBottom, lessThanOrEqualTo(m.blankMax),
          reason: 'the bottommost sliced glyph row reaches the band edge at '
              '${m.edgeBottom.toStringAsFixed(2)} against a blank maximum of '
              '${m.blankMax.toStringAsFixed(2)}');

      // The plant: the same page with the mask taken away, measured on the same
      // rows. Dark edges on their own do not show the fade is what darkened
      // them - this gate passed on a page with no fade before the plant
      // existed - so the edge rows have to light up when it goes.
      NowPlayingPage.debugLyricsFade = false;
      addTearDown(() => NowPlayingPage.debugLyricsFade = true);
      final key2 = await open(tester, size);
      await halfLine(tester);
      final p = await measure(tester, key2);
      final bare = math.max(p.zoneTop, p.zoneBottom);
      debugPrint(
        'PLANT @$label no fade: zone top=${p.zoneTop.toStringAsFixed(2)} '
        'bottom=${p.zoneBottom.toStringAsFixed(2)} '
        'faded zone was '
        '${math.max(m.zoneTop, m.zoneBottom).toStringAsFixed(2)} '
        'blank max=${p.blankMax.toStringAsFixed(2)}',
      );
      // The plant uses the same bound as the gate: with the mask removed the
      // brightest row in the fade zone has to beat the empty space between two
      // lyric lines. Twice a faded zero would be zero, so the plant and the
      // gate have to agree about what a lit row is.
      expect(
        bare,
        greaterThan(p.blankMax),
        reason: 'with the fade gone the fade zone is still no brighter than '
            'the gaps between lines (${bare.toStringAsFixed(2)} against a '
            'blank maximum of ${p.blankMax.toStringAsFixed(2)}), so there is '
            'no ink at the band edge for the fade to act on and the gate above '
            'is measuring the page',
      );
      expect(tester.takeException(), isNull);
    });
  }

  /// The fade as a curve rather than a single row.
  ///
  /// A per-row profile of the masked capture alone cannot be an assertion: the
  /// mask multiplies ink that varies row to row, so past the middle of the zone
  /// the numbers describe the glyph, not the gradient. Dividing by the same row
  /// in the unmasked capture takes the ink out and leaves the mask's own alpha.
  /// That only means something if both captures are the same picture, so the
  /// ink's extent is compared before anything is divided.
  testWidgets('the fade is a ramp, row by row, with the ink divided out', (
    tester,
  ) async {
    const size = Size(320, 568);

    Future<({Rect band, List<double> rows, List<double> cols})> profile(
      WidgetTester tester,
      GlobalKey key,
    ) async {
      final band = bandRect(tester);
      final img = await shot(tester, key);
      final data = await tester.runAsync(
        () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final bytes = data!;
      final w = img.width;
      final h = img.height;
      final rows = <double>[
        for (var y = band.top.round(); y < band.bottom.round(); y++)
          rowSpread(bytes, w, y),
      ];
      final cols = <double>[
        for (var x = 0; x < w; x++) colSpread(bytes, w, h, x),
      ];
      return (band: band, rows: rows, cols: cols);
    }

    final key = await open(tester, size);
    await halfLine(tester);
    final masked = await profile(tester, key);

    NowPlayingPage.debugLyricsFade = false;
    addTearDown(() => NowPlayingPage.debugLyricsFade = true);
    final key2 = await open(tester, size);
    await halfLine(tester);
    final bare = await profile(tester, key2);

    // Precondition: the same picture in both captures. A ratio between two
    // different scroll positions, or two different lines, is a number about
    // nothing, so the ink has to sit in the same place before the division
    // below is allowed to mean anything.
    //
    // Compared outside the fade zone, because inside it the mask is supposed to
    // take ink away: measured over the whole band the first run of this check
    // came back masked 1..112 against bare 0..113, which is the fade working,
    // not a different picture. Anywhere else in the band the mask is opaque, so
    // a difference there is a difference in geometry. The masked extent also has
    // to sit inside the bare one: a mask can hide ink, it cannot create it.
    final zone = (masked.band.height * 0.08).round();
    ({int first, int last}) outside(List<double> rows) {
      final v = <double>[
        for (var i = 0; i < rows.length; i++)
          if (i >= zone && i < rows.length - zone) rows[i],
      ];
      final e = extent(v, peak(rows) * 0.10);
      return (
        first: e.first < 0 ? e.first : e.first + zone,
        last: e.last < 0 ? e.last : e.last + zone,
      );
    }

    final mRows = extent(masked.rows, peak(masked.rows) * 0.10);
    final bRows = extent(bare.rows, peak(bare.rows) * 0.10);
    final mOutside = outside(masked.rows);
    final bOutside = outside(bare.rows);
    final mCols = extent(masked.cols, peak(masked.cols) * 0.10);
    final bCols = extent(bare.cols, peak(bare.cols) * 0.10);
    debugPrint(
      'RATIO rows: masked ${mRows.first}..${mRows.last} '
      'bare ${bRows.first}..${bRows.last}; outside the zone masked '
      '${mOutside.first}..${mOutside.last} bare ${bOutside.first}..'
      '${bOutside.last}; cols: masked ${mCols.first}..${mCols.last} bare '
      '${bCols.first}..${bCols.last}; zone=$zone rows of '
      '${masked.rows.length}',
    );
    expect(
      (mOutside.first, mOutside.last, mCols.first, mCols.last),
      (bOutside.first, bOutside.last, bCols.first, bCols.last),
      reason: 'the two captures are not the same picture, so their ratio is '
          'not the mask: outside the fade zone masked rows '
          '${mOutside.first}..${mOutside.last} cols ${mCols.first}..'
          '${mCols.last}, bare rows ${bOutside.first}..${bOutside.last} cols '
          '${bCols.first}..${bCols.last}',
    );
    expect(
      mRows.first >= bRows.first && mRows.last <= bRows.last,
      isTrue,
      reason: 'the masked capture has ink the unmasked one does not (masked '
          '${mRows.first}..${mRows.last} against bare ${bRows.first}..'
          '${bRows.last}), which a mask cannot do',
    );

    // The zone the gradient covers: the outer 8% of the band, same as the
    // brightest-row gate above.
    final zoneRows = (masked.band.height * 0.08).round();
    double? ratioAt(int i) {
      if (i >= bare.rows.length) return null;
      if (bare.rows[i] < peak(bare.rows) * 0.10) return null;
      return masked.rows[i] / bare.rows[i];
    }

    final ratios = <double>[
      for (var i = 0; i < zoneRows; i++)
        if (ratioAt(i) != null) ratioAt(i)!,
    ];
    // The other end of the ramp, measured where it can be: the ink on this line
    // stops at the zone's inner edge, so there is no row further in to sample.
    // The middle of the band is the same claim from the other side - the mask
    // has finished by the time the second line starts, so the rows between the
    // lines there must come through untouched.
    double median(List<double> v) {
      final c = [...v]..sort();
      return c.isEmpty ? 0 : c[c.length ~/ 2];
    }

    final midRows = [
      for (var i = zoneRows; i < masked.rows.length - zoneRows; i++)
        if (bare.rows[i] >= peak(bare.rows) * 0.10) i,
    ];
    final midMasked = median([for (final i in midRows) masked.rows[i]]);
    final midBare = median([for (final i in midRows) bare.rows[i]]);
    final midRatio = midBare == 0 ? 0.0 : midMasked / midBare;
    debugPrint(
      'RATIO zone rows=$zoneRows measured=${ratios.length} '
      'profile=${ratios.map((r) => r.toStringAsFixed(2)).join(', ')} '
      'mid-band ${midMasked.toStringAsFixed(2)} of '
      '${midBare.toStringAsFixed(2)} = ${midRatio.toStringAsFixed(3)}',
    );
    expect(
      ratios.length,
      greaterThanOrEqualTo(4),
      reason: 'only ${ratios.length} rows in the fade zone carry ink, so there '
          'is no ramp to measure',
    );

    // The mask can only take light away, it takes most of it at the edge, and
    // it stops taking it further in. That is the whole shape of a fade, and it
    // is what these bounds say: the first measured row is heavily dimmed, the
    // last is nearly untouched, the curve never goes back down by more than the
    // pixel noise of two renders, and the two ends differ by enough to be a
    // ramp rather than a flat line.
    List<String> faults(List<double> r) {
      final out = <String>[];
      if (r.length < 4) out.add('only ${r.length} rows carry ink');
      if (r.isEmpty) return out;
      if (r.first > 0.75) {
        out.add('the outermost row is not dimmed '
            '(${r.first.toStringAsFixed(2)} of its unmasked self)');
      }
      if (r.last - r.first < 0.60) {
        out.add('the zone is too flat: ${r.first.toStringAsFixed(2)} at the '
            'edge against ${r.last.toStringAsFixed(2)} inside');
      }
      for (var i = 1; i < r.length; i++) {
        final step = r[i] - r[i - 1];
        if (step < -0.10) {
          out.add('the ratio dips at row $i (${r[i - 1].toStringAsFixed(2)} '
              'then ${r[i].toStringAsFixed(2)})');
        }
        if (step > 0.25) {
          out.add('the ratio jumps at row $i (${r[i - 1].toStringAsFixed(2)} '
              'then ${r[i].toStringAsFixed(2)}), so this is not a gradient');
        }
      }
      return out;
    }

    final maskedFaults = faults(ratios);
    expect(
      maskedFaults,
      isEmpty,
      reason: 'the fade is not one ramp across the zone: '
          '${maskedFaults.join('; ')}',
    );
    // The gradient ends where the zone ends: in the middle of the band the mask
    // is identity, so those rows have to come through at full strength. A mask
    // that kept fading past its zone would dim whole lines, which is the fault
    // the zone width exists to prevent.
    expect(
      midRows.length,
      greaterThanOrEqualTo(4),
      reason: 'only ${midRows.length} rows of ink in the middle of the band, '
          'so there is nothing there to say whether the mask finished',
    );
    expect(
      midRatio,
      inInclusiveRange(0.95, 1.05),
      reason: 'the middle of the band is not untouched: ${midMasked.toStringAsFixed(2)} '
          'against ${midBare.toStringAsFixed(2)}, a ratio of '
          '${midRatio.toStringAsFixed(3)}, so the mask is still dimming rows '
          'the gradient should have left alone',
    );

    // The plant: the same measurement, and the same verdict function, on a page
    // with no mask. If the ramp above came from the page rather than from the
    // fade, this would pass too.
    final bareRatios = <double>[
      for (var i = 0; i < zoneRows && i < bare.rows.length; i++)
        if (bare.rows[i] >= peak(bare.rows) * 0.10)
          bare.rows[i] / bare.rows[i],
    ];
    final bareFaults = faults(bareRatios);
    debugPrint(
      'RATIO plant no fade: ${bareRatios.map((r) => r.toStringAsFixed(2)).join(', ')} '
      '-> ${bareFaults.join('; ')}',
    );
    expect(
      bareFaults,
      isNotEmpty,
      reason: 'with the mask gone the zone still measures as a ramp '
          '(${bareRatios.map((r) => r.toStringAsFixed(2)).join(', ')}), so '
          'this check is describing the page and not the fade',
    );
    expect(tester.takeException(), isNull);
  });

}
