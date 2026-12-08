// ignore_for_file: deprecated_member_use
// Kept outside test/ so the main suite and its analyze budget are unaffected;
// run by .github/workflows/frames.yml.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/bidi_text.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// Ink by difference. Nothing here compares a pixel to a colour. Each piece of
/// the row is found by rendering the row twice, once with the piece and once
/// with it removed, and keeping the pixels that differ. The row is pixel
/// deterministic (row_determinism_test.dart), so any difference is the piece.
///
/// Every number is printed (INK lines in the CI log) before any expect runs,
/// so a failing run still says what it measured. A mask that counts nothing
/// fails instead of passing: counted columns must be above zero.
const _title = 'أغنية طويلة جدا Song Title Number Seven';

enum _T { text, clip, transparent, box }

enum _D { text, transparent }

class _Frame {
  final Uint8List rgba;
  final int w, h;
  _Frame(this.rgba, this.w, this.h);
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Size? titleSize;
  Rect? rowRect;
  Rect? lastRow;

  Future<_Frame> render(
    WidgetTester tester,
    _T t,
    _D d, {
    bool collide = false,
    double width = 320,
    bool real = false,
    String? shot,
  }) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    final style = TextStyle(color: modernPalette.text);
    const clear = TextStyle(color: Colors.transparent);
    TextStyle durStyle(_D d) => d == _D.text
        ? TextStyle(
            color: modernPalette.text.withValues(alpha: 0.6),
            fontSize: 12,
          )
        : const TextStyle(color: Colors.transparent, fontSize: 12);
    Widget title;
    switch (t) {
      case _T.text:
        title = UserText(
          _title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      case _T.clip:
        title = UserText(
          _title,
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: style,
        );
      case _T.transparent:
        title = UserText(
          _title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: clear,
        );
      case _T.box:
        title = SizedBox(width: titleSize!.width, height: titleSize!.height);
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Center(
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Material(
                color: modernPalette.panelBg,
                child: SizedBox(
                  width: width,
                  child: Stack(
                    children: [
                      ListTile(
                        dense: true,
                        title: title,
                        subtitle: const SizedBox(height: 16),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!collide) Text('4:12', style: durStyle(d)),
                            if (real) ...[
                              // The library row's own trailing controls
                              // (library_page.dart _row): favorite and menu.
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.favorite_border,
                                  size: 18,
                                  color: modernPalette.text,
                                ),
                                onPressed: () {},
                              ),
                              PopupMenuButton<String>(
                                icon: Icon(
                                  Icons.more_vert,
                                  size: 18,
                                  color: modernPalette.text,
                                ),
                                padding: EdgeInsets.zero,
                                itemBuilder: (_) => const [],
                              ),
                            ] else
                              const SizedBox(width: 40, height: 40),
                          ],
                        ),
                      ),
                      // The planted defect: the duration drawn over the title
                      // instead of in the trailing slot.
                      if (collide)
                        Positioned(
                          right: 60,
                          top: 22,
                          child: Text('4:12', style: durStyle(d)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    lastRow = tester.getRect(find.byType(ListTile));
    if (shot != null && Platform.environment['SHOTS_DIR'] != null) {
      await savePng(tester, key, '${Platform.environment['SHOTS_DIR']}/$shot.png');
    }
    if (t == _T.text && d == _D.text) {
      titleSize = tester.getSize(find.byType(UserText));
      rowRect = tester.getRect(find.byType(ListTile));
    }
    final img = (await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return b.toImage();
    }))!;
    final data = (await tester.runAsync(
      () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    return _Frame(data, img.width, img.height);
  }

  /// Pixels that differ between two frames, split by whether they fall inside
  /// the row's own rect. Returns the per-column counts inside, and how many
  /// differing pixels were left outside (excluded).
  ({List<int> cols, int inside, int excluded}) diff(
    _Frame a,
    _Frame b,
    Rect row,
  ) {
    final cols = List<int>.filled(a.w, 0);
    var inside = 0, excluded = 0;
    for (var y = 0; y < a.h; y++) {
      for (var x = 0; x < a.w; x++) {
        final i = (y * a.w + x) * 4;
        if (a.rgba[i] != b.rgba[i] ||
            a.rgba[i + 1] != b.rgba[i + 1] ||
            a.rgba[i + 2] != b.rgba[i + 2]) {
          if (row.contains(Offset(x + 0.5, y + 0.5))) {
            cols[x]++;
            inside++;
          } else {
            excluded++;
          }
        }
      }
    }
    return (cols: cols, inside: inside, excluded: excluded);
  }

  List<int> inkCols(List<int> c) => [
    for (var x = 0; x < c.length; x++)
      if (c[x] > 0) x,
  ];

  String span(List<int> c) =>
      c.isEmpty ? 'none' : '${c.first}..${c.last} (${c.length} cols)';

  testWidgets('title ink and duration ink never share a column; the '
      'transparent frame is the same as an empty box', (tester) async {
    final full = await render(tester, _T.text, _D.text);
    final row = rowRect!;
    debugPrint(
      'INK frame=${full.w}x${full.h} row=$row titleBox=$titleSize',
    );
    final noTitle = await render(tester, _T.transparent, _D.text);
    final boxTitle = await render(tester, _T.box, _D.text);
    final noDur = await render(tester, _T.text, _D.transparent);

    // Which one is painting: transparent text vs an empty box of the same
    // size. Any difference means the transparent text still paints something.
    final tvb = diff(noTitle, boxTitle, Rect.fromLTWH(0, 0, 420, 400));
    debugPrint(
      'INK transparentVsBox differing=${tvb.inside} (whole frame, must be 0)',
    );

    final titleInk = diff(full, noTitle, row);
    final durInk = diff(full, noDur, row);
    final tc = inkCols(titleInk.cols);
    final dc = inkCols(durInk.cols);
    final shared = tc.toSet().intersection(dc.toSet());
    debugPrint(
      'INK title: ${titleInk.inside} px inside row, ${titleInk.excluded} '
      'excluded outside row, cols ${span(tc)}',
    );
    debugPrint(
      'INK duration: ${durInk.inside} px inside row, ${durInk.excluded} '
      'excluded outside row, cols ${span(dc)}',
    );
    debugPrint('INK shared columns: ${shared.length} ${shared.take(8)}');

    expect(tvb.inside + tvb.excluded, 0, reason: 'transparent text paints');
    expect(tc.length, greaterThan(20), reason: 'title mask measured nothing');
    expect(dc.length, greaterThan(5), reason: 'duration mask measured nothing');
    expect(shared, isEmpty, reason: 'title and duration ink share columns');
  });

  testWidgets('the ellipsis lands at the visual end of an Arabic-first title',
      (tester) async {
    final full = await render(tester, _T.text, _D.text);
    final row = rowRect!;
    final clipped = await render(tester, _T.clip, _D.text);
    final ell = diff(full, clipped, row);
    final tc = inkCols(ell.cols);
    // Title ink from the earlier method, for the visual end: an RTL title
    // starts at the right edge and ends at its left.
    final noTitle = await render(tester, _T.transparent, _D.text);
    final titleCols = inkCols(diff(full, noTitle, row).cols);
    final centre = (titleCols.first + titleCols.last) / 2;
    debugPrint(
      'INK ellipsis: ${ell.inside} px inside row, ${ell.excluded} excluded, '
      'cols ${span(tc)}, title ink ${span(titleCols)}, title centre $centre',
    );
    // The ellipsis replaces the glyphs it truncates, so the difference is the
    // dropped tail plus the dots, not the dots alone. What identifies the
    // visual end: the difference reaches the title's own left edge (the end of
    // an RTL title) and leaves the start of the title, on the right, untouched.
    final width = titleCols.last - titleCols.first;
    final untouchedRight = titleCols.last - tc.last;
    debugPrint(
      'INK ellipsis edge gap left=${tc.first - titleCols.first} '
      'untouched right=$untouchedRight of title width $width',
    );
    expect(tc.length, greaterThan(2), reason: 'ellipsis mask measured nothing');
    expect(
      tc.first - titleCols.first,
      lessThanOrEqualTo(3),
      reason: 'ellipsis does not reach the left (visual end) of the title',
    );
    expect(
      untouchedRight,
      greaterThan(width * 0.25),
      reason: 'the start of the title (right edge) was altered by truncation',
    );
  });

  // Control for the shared-columns check above: the same measurement on a row
  // where the duration is drawn over the title must report shared columns, or
  // "0 shared" in the real test has never been seen to fail.
  testWidgets('plant: a duration drawn over the title is caught', (
    tester,
  ) async {
    await render(tester, _T.text, _D.text); // sets rowRect
    final row = rowRect!;
    final full = await render(tester, _T.text, _D.text, collide: true);
    final noTitle = await render(tester, _T.transparent, _D.text, collide: true);
    final noDur = await render(tester, _T.text, _D.transparent, collide: true);
    final tc = inkCols(diff(full, noTitle, row).cols);
    final dc = inkCols(diff(full, noDur, row).cols);
    final shared = tc.toSet().intersection(dc.toSet());
    debugPrint(
      'INK PLANT title ${span(tc)}, duration ${span(dc)}, '
      'shared columns: ${shared.length} ${shared.take(8)}',
    );
    expect(dc.length, greaterThan(5), reason: 'plant drew no duration');
    expect(
      shared,
      isNotEmpty,
      reason: 'the shared-columns check cannot fail: a planted overlap passed',
    );
  });

  // The guard on the layout, not the instrument: the library row's real
  // ListTile with its real trailing controls (the search results use the same
  // _EntryList row, library_page.dart _searchResults), at narrow widths. If
  // the layout ever pushes the title into the duration, columns are shared.
  for (final w in [320.0, 280.0, 260.0, 200.0]) {
    testWidgets('real row at ${w.toInt()} wide: title and duration share no '
        'column', (tester) async {
      final full = await render(
        tester,
        _T.text,
        _D.text,
        width: w,
        real: true,
        shot: 'row_real_w${w.toInt()}',
      );
      final row = lastRow!;
      // Pixel width each part takes, from the render tree.
      final sTitle = tester.getSize(find.byType(UserText));
      final sDur = tester.getSize(find.text('4:12'));
      final sFav = tester.getSize(
        find.ancestor(
          of: find.byIcon(Icons.favorite_border),
          matching: find.byType(IconButton),
        ),
      );
      final sMenu = tester.getSize(find.byType(PopupMenuButton<String>));
      debugPrint(
        'INK WIDTHS w=${w.toInt()} row=${row.width} title=${sTitle.width} '
        'duration=${sDur.width} favourite=${sFav.width} menu=${sMenu.width} '
        'trailing=${sDur.width + sFav.width + sMenu.width}',
      );
      final noTitle = await render(
        tester,
        _T.transparent,
        _D.text,
        width: w,
        real: true,
      );
      final noDur = await render(
        tester,
        _T.text,
        _D.transparent,
        width: w,
        real: true,
      );
      final tc = inkCols(diff(full, noTitle, row).cols);
      final dc = inkCols(diff(full, noDur, row).cols);
      final shared = tc.toSet().intersection(dc.toSet());
      debugPrint(
        'INK REAL w=${w.toInt()} row=$row title ${span(tc)}, '
        'duration ${span(dc)}, shared ${shared.length} ${shared.take(8)}',
      );
      expect(tc.length, greaterThan(10), reason: 'title mask measured nothing');
      expect(dc.length, greaterThan(5), reason: 'duration mask measured nothing');
      expect(shared, isEmpty, reason: 'title ink reaches the duration');
    });
  }
}
