import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

GxLibrary lib() {
  final l = GxLibrary();
  final cover = File('test/fixtures/cover.png').readAsBytesSync();
  for (final t in demoTracks(cover: cover)) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album;
  }
  l.favorites.add('/demo/blue_hour.mp3');
  l.createPlaylist('قائمة الصباح', paths: const ['/demo/blue_hour.mp3'], id: 'pl-a');
  return l;
}

void main() {
  // This file draws Arabic tabs and saves the result as a screenshot, and it
  // was the one file in the suite that never loaded the test fonts: the shot
  // it produced was boxes, and a shot that cannot be read is not a check.
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(
    WidgetTester tester,
    double width, {
    GlobalKey? shotKey,
  }) async {
    tester.view.physicalSize = Size(width, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final app = MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib(),
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onScan: () async => 'Scanning',
        ),
      );
    await tester.pumpWidget(
      shotKey == null ? app : RepaintBoundary(key: shotKey, child: app),
    );
    await tester.pumpAndSettle();
  }

  IconData moreIcon(WidgetTester tester) {
    final button = tester.widget<IconButton>(
      find.byKey(const ValueKey('lib-tabs-next')),
    );
    return glyphOf(button.icon)!;
  }

  testWidgets('the tabs chevron leans at the edge that hides tabs', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    expect(GxL10n.rtl, isTrue);
    // 420 with seven Arabic tabs leaves tabs past the left edge, which is
    // where the strip shows the button.
    await pump(tester, 420);
    expect(find.byKey(const ValueKey('lib-tabs-more')), findsOneWidget);
    // chevron_right mirrors under RTL, so in Arabic it paints pointing left,
    // at the hidden tabs. The test pins the choice because the mirroring is
    // what makes it correct: swapping in chevron_left here flipped the arrow
    // away from the tabs it offers.
    expect(moreIcon(tester), Icons.chevron_right);

    GxL10n.lang = GxLang.en;
    await pump(tester, 420);
    expect(moreIcon(tester), Icons.chevron_right);
  });

  testWidgets('the Arabic in that screenshot is letters, not boxes', (
    tester,
  ) async {
    // The guard for the line above: with a real Arabic face eight alefs are
    // narrower than eight meems, and with the missing-glyph box every
    // character has one advance, so the two widths are equal. Measured, not
    // assumed - the file drew boxes for as long as it did because nothing
    // measured its own screenshot.
    double width(String text) {
      final p = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            fontSize: 24,
            fontFamily: 'Roboto',
            // The app's own fallback, from GxTheme: Roboto has no Arabic.
            fontFamilyFallback: ['NotoSansArabic'],
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      return p.width;
    }

    final alefs = width('ا' * 8);
    final meems = width('م' * 8);
    expect(alefs, greaterThan(0));
    expect(
      alefs,
      isNot(closeTo(meems, 0.5)),
      reason: 'eight alefs and eight meems measured the same width '
          '($alefs vs $meems): every glyph is the same box, so the test fonts '
          'are not loaded and the screenshot is unreadable',
    );
  });

  testWidgets('a scrolled strip fades the tab it cuts at its start edge', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    final shot = GlobalKey();
    await pump(tester, 320, shotKey: shot);
    // Before any scroll the strip sits at its first tab: nothing is hidden
    // behind the start edge, so there is nothing to fade.
    expect(find.byKey(const ValueKey('lib-tabs-fade-start')), findsNothing);

    // Walk to the last tab, which scrolls the strip away from its first one.
    // The walk stops when the strip runs out of tabs rather than after a fixed
    // number of steps: with the test fonts loaded the Arabic labels are
    // narrower than the boxes that used to stand in for them, so the strip
    // reaches its end sooner and a sixth tap found no button to press.
    final next = find.byKey(const ValueKey('lib-tabs-next'));
    for (var i = 0; i < 6 && next.evaluate().isNotEmpty; i++) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('lib-tabs-fade-start')), findsOneWidget);

    final shots = Platform.environment['SHOTS_DIR'];
    if (shots != null) {
      await savePng(tester, shot, p.join(shots, 'strip_scrolled_ar.png'));
    }

    // Measured, not assumed: at the edge the strip cuts a tab at, the panel
    // colour has to be all there is. A letter surviving there is exactly the
    // defect the fade exists to prevent: "ألبومات" cut to "مات" reads as a
    // different word.
    final strip = tester.getRect(find.byType(TabBar));
    final image = await tester.runAsync(() async {
      final boundary =
          shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return boundary.toImage();
    });
    final data = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final base = modernPalette.panelBg;
    var worst = 0.0;
    // The outer 12px: inside the fully opaque half of the 32px fade.
    for (var y = strip.top.round() + 10; y < strip.bottom.round() - 10; y++) {
      for (var x = strip.right.round() - 12;
          x < strip.right.round() - 2;
          x++) {
        final o = (y * image!.width + x) * 4;
        final px = Color.fromARGB(
          255,
          data!.getUint8(o),
          data.getUint8(o + 1),
          data.getUint8(o + 2),
        );
        for (final d in [
          (px.r - base.r).abs(),
          (px.g - base.g).abs(),
          (px.b - base.b).abs(),
        ]) {
          if (d > worst) worst = d;
        }
      }
    }
    expect(
      worst,
      lessThan(0.03),
      reason: 'a tab label survived the fade at the start edge',
    );
  });
}
