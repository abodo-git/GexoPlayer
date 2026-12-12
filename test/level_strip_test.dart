import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The level strip under the title, at 1x and at 2x text.
///
/// The strip is a meter: sixteen bars, four pixels wide, three apart, sixteen
/// tall. It is drawn at the size it is seen at, and its rows are counted as
/// fixed - they do not follow the text - in the budget that sizes the cover. If
/// the strip grew with the text setting, that budget would be wrong in the
/// direction that gives the cover height the window does not have, and the
/// transport would be the thing that left the window.
///
/// So the property measured here is not "the strip is somewhere on screen". It
/// is that the strip keeps its declared geometry when the text doubles: the
/// same sixteen bars, the same four-pixel width, the same three-pixel gaps, the
/// same 109-pixel extent, still centred, still inside the window, no overflow.
/// The same extent is asserted at both scales, which is the point: a meter that
/// doubles with the text is a meter that lies about its own budget.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree - not just a wrapper - is at 2x.
///
/// Three plants, and what each one proved:
///   - bar width 4 -> 8, still sixteen bars: all four cases fail on the bar
///     width, before the extent is even measured.
///   - bar width made to follow the text scale: the 1x case still passes (109
///     wide) and all three 2x cases fail. This is the plant that shows the 2x
///     cases are doing work the 1x case cannot, which is the whole point of
///     measuring the strip at two scales.
///   - the gap the page hands the strip, 3 -> 30: every case fails on the
///     extent (514), with bars outside the window (5 at 360 wide, 7 at 280) and
///     "A RenderFlex overflowed by 154 pixels on the right". That is the plant
///     that shows the extent and outside-window checks are live, not the width
///     check alone.
const double barWidth = 4;
const double barGap = 3;
const int barCount = 16;
const double extent = barCount * barWidth + (barCount - 1) * barGap;

Future<void> open(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
    home: NowPlayingPage(
      engine: engine,
      changes: ValueNotifier(0),
      position: ValueNotifier(const Duration(seconds: 65)),
      duration: ValueNotifier(const Duration(minutes: 3, seconds: 41)),
      palette: modernPalette,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(360, 480), 1.0),
    (const Size(360, 480), 2.0),
    (const Size(280, 700), 2.0),
    (const Size(420, 820), 2.0),
  ]) {
    testWidgets('the level strip keeps its geometry at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text',
        (tester) async {
      await open(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(NowPlayingPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final bars = find
          .byWidgetPredicate((w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('level-bar-'))
          .evaluate()
          .toList();
      expect(bars.length, barCount,
          reason: 'the strip drew ${bars.length} bars, not $barCount');

      final rects = [
        for (final b in bars) tester.getRect(find.byWidget(b.widget)),
      ];
      final widths = {for (final r in rects) r.width.roundToDouble()};
      expect(widths, {barWidth},
          reason: 'the bars are not $barWidth wide at ${c.$2}x: $widths');

      final left = rects.first.left;
      final right = rects.last.right;
      final measured = right - left;
      final centre = (left + right) / 2;
      final window = Offset.zero & c.$1;
      final outside = [
        for (var i = 0; i < rects.length; i++)
          if (rects[i].left < window.left - 0.5 ||
              rects[i].right > window.right + 0.5 ||
              rects[i].top < window.top - 0.5 ||
              rects[i].bottom > window.bottom + 0.5)
            'bar $i ${rects[i]}',
      ];
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('level ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          '${rects.length} bars, extent ${measured.toStringAsFixed(1)}, '
          'centre ${centre.toStringAsFixed(1)}, '
          '${outside.length} outside, overflow ${overflow ?? "none"}');

      expect(measured, closeTo(extent, 0.5),
          reason: 'the strip is ${measured.toStringAsFixed(1)} wide at '
              '${c.$2}x, not $extent: it followed the text');
      expect(centre, closeTo(c.$1.width / 2, 1),
          reason: 'the strip is not centred: $centre in a '
              '${c.$1.width.toInt()}-wide window');
      expect(outside, isEmpty,
          reason: 'these bars are outside the window: ${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the now playing page overflowed at ${c.$1.width.toInt()}x'
              '${c.$1.height.toInt()} with ${c.$2}x text');
    });
  }
}
