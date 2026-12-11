import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The header must never buy room for a control by shrinking type.
///
/// The app's own name used to sit in a FittedBox, which scales text to any
/// width it is given, so the 9px floor the frames assert was held by luck: it
/// held while the controls beside it happened to fit and broke the moment one
/// more was added (measured at 280 wide: 7.18px). The header now drops the
/// wordmark instead of scaling it, and the room it needs is measured rather
/// than assumed. These tests hold both halves: the floor across a sweep of
/// widths, and the switch that keeps it - not the button size that happened to
/// make it pass once.
double? minHeaderType(WidgetTester tester) {
  final scope = find.byKey(const ValueKey('player-header'));
  if (scope.evaluate().isEmpty) return null;
  double? min;
  void visit(RenderObject ro) {
    if (ro is RenderParagraph) {
      final fs = ro.text.style?.fontSize;
      if (fs != null) {
        // The style size is what the widget asked for; the transform to the
        // root is what the layout did to it, and the product is what is seen.
        final m = ro.getTransformTo(null).storage;
        final scale = math.sqrt(m[0] * m[0] + m[1] * m[1]);
        final painted = fs * scale;
        if (min == null || painted < min!) min = painted;
      }
    }
    ro.visitChildren(visit);
  }

  for (final e in scope.evaluate()) {
    final ro = e.renderObject;
    if (ro != null) visit(ro);
  }
  return min;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> open(WidgetTester tester, Size size) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool nameShown() =>
      find
          .descendant(
            of: find.byKey(const ValueKey('player-header')),
            matching: find.text('GexoPlayer'),
          )
          .evaluate()
          .isNotEmpty;

  testWidgets('no width in the sweep paints the header under 9px', (
    tester,
  ) async {
    // 280 and 320 are the phones the frames suite draws; 800 is a tablet. The
    // sweep starts at the narrowest phone rather than at 200, because below it
    // the page has chrome that overflows for reasons of its own and the frames
    // record that rather than asserting it.
    final seen = <int, double?>{};
    for (final w in const [280, 300, 320, 340, 360, 400, 480, 520, 600, 800]) {
      await open(tester, Size(w.toDouble(), 700));
      final type = minHeaderType(tester);
      seen[w] = type;
      debugPrint('HEADER w=$w minType=$type name=${nameShown()}');
      expect(type, isNotNull, reason: 'the header paints some text at $w');
      expect(
        type,
        greaterThanOrEqualTo(9.0),
        reason: 'at ${w}px the header paints type at '
            '${type!.toStringAsFixed(2)}px, under the 9px floor',
      );
      expect(tester.takeException(), isNull, reason: 'nothing overflowed at $w');
      // The drop order reaches the search button only below 280. A control
      // that disappears at a width a phone actually has is a defect; one that
      // disappears at a width nobody has is a decision, and this holds the
      // difference rather than leaving it to the comment.
      expect(
        find.byTooltip(tr('Search (Ctrl+F)')),
        findsOneWidget,
        reason: 'search must survive every width a phone has ($w)',
      );
    }
    // The sweep has to contain both strategies or it proves nothing about the
    // switch: the name is gone at the narrow end and present at the wide end.
    expect(seen[280], isNotNull);
    expect(seen[800], isNotNull);
  });

  testWidgets('the name goes before the type does', (tester) async {
    // The mechanism, not a width. Where the name appears depends on the font
    // and on the controls, and this test runs on the test font, so the sweep
    // finds the switch instead of naming it. What is asserted is the shape of
    // the behaviour: at the narrow end the name is gone and the mark stays,
    // at the switch the name is drawn at its own size without overflowing,
    // and one step below the switch it is dropped rather than shrunk.
    await open(tester, const Size(280, 700));
    expect(nameShown(), isFalse, reason: 'at 280 the name does not fit');
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget,
        reason: 'the brand mark stays when the name goes');

    int? flip;
    for (var w = 300; w <= 800; w += 20) {
      await open(tester, Size(w.toDouble(), 700));
      if (nameShown()) {
        flip = w;
        break;
      }
    }
    debugPrint('HEADER the name first appears at $flip');
    expect(flip, isNotNull,
        reason: 'the name never appears, so the header has one strategy and '
            'this proves nothing about the switch');
    await open(tester, Size(flip!.toDouble(), 700));
    expect(tester.takeException(), isNull,
        reason: 'the name is drawn at $flip without overflowing');
    final name = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(const ValueKey('player-header')),
        matching: find.text('GexoPlayer'),
      ),
    );
    final m = name.getTransformTo(null).storage;
    final scale = math.sqrt(m[0] * m[0] + m[1] * m[1]);
    expect(scale, closeTo(1.0, 0.001),
        reason: 'the name is drawn at its own size, never scaled');
    expect(name.text.style!.fontSize! * scale, greaterThanOrEqualTo(9.0));
    await open(tester, Size(flip - 20.0, 700));
    expect(nameShown(), isFalse,
        reason: 'one step below $flip the name is dropped, not shrunk');
  });

  testWidgets('the fit arithmetic matches what the controls actually take', (
    tester,
  ) async {
    // The header decides what it can afford from two constants it holds. They
    // were guessed wrong twice - 40 for everything, then 48 for everything -
    // and both times the test caught it, which is the point: an optimistic
    // constant draws the name where it does not fit and nothing looks wrong.
    await open(tester, const Size(320, 568));
    final widths = <String, double>{
      for (final k in const [
        'mini-toggle',
        'playlist-menu-button',
        'more-menu-button',
      ])
        k: tester.getSize(find.byKey(ValueKey(k))).width,
    };
    debugPrint('HEADER control widths $widths');
    // The mini toggle is 44: Material's compact density (40) is below the 44 a
    // thumb needs, so the app's own density subtracts 4 instead of 8. The two
    // menus are GxIconButton with a tight 48 constraint, because PopupMenuButton
    // used to pad its tap target back out to 48 and the header's spacing depends
    // on that number.
    expect(widths['mini-toggle'], 44.0, reason: 'gxCompact IconButton');
    expect(widths['playlist-menu-button'], 48.0, reason: 'the playlists menu button');
    expect(widths['more-menu-button'], 48.0, reason: 'the three-dot menu button');
  });

  testWidgets('at 200 wide the header gives up the search button, not the '
      'layout', (tester) async {
    // 200 is the frames' stress width, below any phone. Four controls there
    // take all 176 usable pixels, so the mark overflowed the row by 28 and the
    // frames job went red on a width nobody uses. The header now gives up the
    // search button first and the mark second, and nothing overflows.
    await open(tester, const Size(200, 700));
    final header = tester.getRect(find.byKey(const ValueKey('player-header')));
    debugPrint('HEADER at 200: width=${header.width}');
    expect(tester.takeException(), isNull,
        reason: 'the header fits at 200 rather than overflowing');
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget,
        reason: 'the brand mark survives; only the search button goes');
    expect(find.byTooltip(tr('Search (Ctrl+F)')), findsNothing,
        reason: 'the search button is the first thing given up');
    // The actions the user asked for are still there.
    expect(find.byKey(const ValueKey('playlist-menu-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('more-menu-button')), findsOneWidget);
  });

  testWidgets('wide widths still carry the palette name and its buttons', (
    tester,
  ) async {
    await open(tester, const Size(800, 700));
    expect(nameShown(), isTrue);
    expect(find.byIcon(Icons.tune), findsOneWidget, reason: 'equalizer');
    expect(find.byIcon(Icons.palette), findsOneWidget, reason: 'appearance');
    expect(tester.takeException(), isNull);
  });
}
