import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's tab strip at 2x, in both languages.
///
/// Seven tabs in a scrolling strip. The strip's height is the tab bar's own fixed
/// height, not the label's, so a label that grows with the text setting is the
/// thing that gets cut - and a cut label is not an overflow: the bar reports
/// nothing. The padding was already tightened once at 1x because a tab was cut by
/// 3.5 pixels at the strip's edge; nothing has measured the labels at 2x, where
/// they are twice as tall.
///
/// Thresholds, named first, in every case:
///   - the strip draws its tabs, and every tab label needs no more height than
///     its box gives it;
///   - the strip is inside the window;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic, 900x620 at 2x in Arabic,
/// and 360x480 at 2x in both languages: the bar is 48 tall, each label's box is
/// 46, and all seven labels fit at both scales and in both languages. The strip
/// scrolls rather than squeezing, so this is a guard.
///
/// The floor cases also check that the last tab can be reached: the strip scrolls,
/// so a tab that scrolls away in the wrong direction is a section a person cannot
/// open. At 360x480 the last tab comes to 201..306 in English and 54..112 in
/// Arabic after dragging the strip to its end - the drag points the way the strip
/// scrolls, left in English and right in Arabic.
///
/// Plant, and it fired: isScrollable false. Every case fails at once with multiple
/// exceptions and the bar measuring 380x100000, which is the strip refusing to
/// lay out rather than the guard on labels catching it - so what this file proves
/// about reach is that a strip that cannot scroll breaks loudly, not that it
/// silently strands a tab.
///
/// One plant: the tab label style set to 40. All four cases fail with every label
/// cut - "Albums needs 114.0, has 46.0" at 2x, "needs 57.0, has 46.0" at 1x - and
/// the Arabic labels fail the same way. The clipping check is live.
Future<void> openLibrary(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (var a = 0; a < 3; a++) {
    final path = '/m/album${a.toString().padLeft(2, '0')}-0.mp3';
    lib.entries[path] = GxEntry(
      path,
      'Track 1',
      artist: 'Artist ${a.toString().padLeft(2, '0')}',
      album: 'Album ${a.toString().padLeft(2, '0')}',
    )..durationMs = 200000;
  }
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: LibraryPage(
      library: lib,
      palette: modernPalette,
      onChanged: () {},
      onPlay: (t, s) async {},
      onAdd: (t) async {},
      onPlayNext: (t) async {},
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 600), 1.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
    // The floor, in both languages: the strip is scrollable, so the question there
    // is not whether the labels fit but whether the last tab can be reached.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the library tabs hold their labels at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}',
        (tester) async {
      await openLibrary(tester, c.$1, c.$2, c.$3);

      final bar = find.byType(TabBar);
      expect(bar, findsOneWidget, reason: 'the tab strip is not drawn');
      final barRect = tester.getRect(bar);

      final clipped = <String>[];
      var labels = 0;
      for (final e in find
          .descendant(of: bar, matching: find.byType(Text))
          .evaluate()) {
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        labels++;
        if (need > rb.size.height + 0.5) {
          clipped.add('"${(e.widget as Text).data}" needs '
              '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
        }
      }
      final window = Offset.zero & c.$1;
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('library tabs ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: bar ${barRect.width.toStringAsFixed(0)}x'
          '${barRect.height.toStringAsFixed(0)}, $labels labels, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

      expect(labels, greaterThan(2),
          reason: 'the strip drew only $labels labels');
      expect(clipped, isEmpty,
          reason: 'these tab labels are cut off by the bar: '
              '${clipped.join("; ")}');
      expect(barRect.left, greaterThanOrEqualTo(window.left - 0.5));
      expect(barRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the strip is wider than the window');
      // The last tab has to be reachable: the strip scrolls, and a tab that
      // scrolls away in the wrong direction is a section a person cannot open. The
      // drag points the way the strip scrolls - left in English, right in Arabic.
      final lastTab = find.text(tr('Playlists'));
      for (var i = 0; i < 8; i++) {
        if (lastTab.evaluate().isNotEmpty) {
          final r = tester.getRect(lastTab);
          if (r.left >= window.left - 0.5 && r.right <= window.right + 0.5) break;
        }
        await tester.drag(bar, Offset(c.$3 == GxLang.ar ? 220 : -220, 0));
        await tester.pumpAndSettle();
      }
      expect(lastTab, findsOneWidget,
          reason: 'the last tab is not drawn at ${c.$2}x in ${c.$3.name}');
      final lastRect = tester.getRect(lastTab);
      // ignore: avoid_print
      print('last tab ${c.$3.name}: ${lastRect.left.toStringAsFixed(0)}..'
          '${lastRect.right.toStringAsFixed(0)} in a window 0..'
          '${c.$1.width.toInt()}');
      expect(lastRect.left, greaterThanOrEqualTo(window.left - 0.5),
          reason: 'the last tab starts ${window.left - lastRect.left} px before '
              'the window after dragging the strip to its end');
      expect(lastRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the last tab runs ${lastRect.right - window.right} px past the '
              'window after dragging the strip to its end');

      expect(overflow, isNull, reason: 'the library page overflowed at 2x');
    });
  }
}
