import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/seek_slider.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The now playing page at the window's floor and at a large text setting.
///
/// The page's cover is sized from the space left after the rows above and below
/// it, and that rule was measured at the default text size on a roomy window.
/// Two things are asked here that were not: whether the page still fits at the
/// smallest window it is allowed to be (the 360x480 floor), and whether it fits
/// when the text under those rows is twice as tall.
///
/// Threshold, named first: at each case, every interactive control the page
/// draws is fully inside the window, nothing overflows, and the count of
/// controls measured is above zero. The 1x case runs first as the control: if
/// 1x failed at the floor, the measurement would be wrong and not the app.
Future<void> open(WidgetTester tester, Size size, double scale,
    {GxLang lang = GxLang.en}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final engine = AudioEngine(
    backend: FakeBackend(),
    onChanged: () {},
    checkFiles: false,
  );
  engine.playlist.add(demoTracks(
    cover: File('test/fixtures/cover.png').readAsBytesSync(),
  ));
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
      child: NowPlayingPage(
        engine: engine,
        changes: ValueNotifier(0),
        position: ValueNotifier(const Duration(seconds: 65)),
        duration: ValueNotifier(const Duration(minutes: 3, seconds: 41)),
        palette: modernPalette,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  // size, text scale, and the cover this page should show there.
  //
  // The third number is the rule's own output, recorded rather than inferred:
  // at the floor with 2x text the cover is zero. That is intended. The cover is
  // the only thing on this screen that is decoration, the lyrics band already
  // yields to zero, and the transport is the page, so the cover gives before a
  // play button leaves the window.
  //
  // The 320 case is a guard and not a promise: a phone at 320 dp is real, and
  // what must not happen there is a control leaving the window or an overflow.
  // It says nothing about the cover or the lyrics, so the third number is null
  // and the cover is printed rather than asserted.
  for (final c in <(Size, double, double?, GxLang)>[
    (const Size(360, 480), 1.0, 80.0, GxLang.en),
    (const Size(360, 480), 2.0, 0.0, GxLang.en),
    (const Size(420, 820), 2.0, 240.0, GxLang.en),
    (const Size(320, 480), 2.0, null, GxLang.en),
    // Arabic at the floor with 2x text: its lines are taller at the same size,
    // and this is the case that found the column four pixels over - the cover
    // and the lyrics were both already zero, so the gap under the transport is
    // what gives.
    (const Size(360, 480), 2.0, 0.0, GxLang.ar),
    (const Size(420, 820), 2.0, 240.0, GxLang.ar),
  ]) {
    testWidgets('now playing fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in '
        '${c.$4 == GxLang.ar ? "ar" : "en"}', (tester) async {
      await open(tester, c.$1, c.$2, lang: c.$4);

      // The scale arrived, before anything measured under it is trusted.
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(NowPlayingPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the page never received the ${c.$2}x scale: it reads '
              '$arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      var measured = 0;
      final outside = <String>[];
      for (final element in find
          .byWidgetPredicate((w) =>
              w is GxIconButton ||
              w is IconButton ||
              w is GxSeekSlider ||
              w is Slider)
          .evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        if (rect.isEmpty) continue;
        measured++;
        final w = element.widget;
        final name = w is GxIconButton
            ? 'icon:${w.tooltip}'
            : w is GxSeekSlider
                ? 'seek'
                : w.runtimeType.toString();
        if (rect.left < window.left - 0.5 ||
            rect.right > window.right + 0.5 ||
            rect.top < window.top - 0.5 ||
            rect.bottom > window.bottom + 0.5) {
          outside.add('$name ${rect.top.toStringAsFixed(0)}..'
              '${rect.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      final cover = tester.getSize(find.byKey(const ValueKey('np-cover')));
      // ignore: avoid_print
      print('now playing ${c.$1.width.toInt()}x${c.$1.height.toInt()} '
          'at ${c.$2}x ${c.$4 == GxLang.ar ? "ar" : "en"}: '
          'cover ${cover.width.toStringAsFixed(0)}, '
          '$measured controls, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      if (c.$3 != null) {
        expect(cover.width, closeTo(c.$3!, 0.5),
            reason: 'the cover rule gives ${cover.width} here, not ${c.$3}');
      }

      expect(measured, greaterThan(0),
          reason: 'the page drew no interactive control to measure');
      expect(outside, isEmpty,
          reason: 'these controls are outside the window: '
              '${outside.join(", ")}');
      expect(overflow, isNull,
          reason: 'the page overflowed at ${c.$2}x text');
    });
  }
}
