import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/seek_slider.dart';

import 'support.dart';


/// The seek row's two time labels at 2x, in the wide split and at the floor.
///
/// The row is a slider with two labels under it: the position on one side, the
/// length (or what is left) on the other, with a Spacer between them. At 2x each
/// label is twice as wide, and the row has no wrap: if the two together outgrow
/// the width, the Spacer collapses to nothing and then the row overflows. The
/// labels are drawn in their own boxes, so a row that fits can still cut a
/// label.
///
/// Thresholds, named first, in every case:
///   - both time labels are drawn and the slider is on screen;
///   - each label is inside the window, and each needs no more height than its
///     box gives it;
///   - the labels do not overlap each other or the slider;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 1200x800, 900x620 (English and Arabic) and 420x600 (Arabic), all
/// at 2x: two labels, 78x43 each, a slider 24 tall, both labels inside the
/// window, neither needing more height than its box, no overlap with each other
/// or with the slider, no overflow. The row has room at every size the app
/// allows, so this is a guard rather than a fix.
///
/// Two plants, and what each proved:
///   - the label box given a fixed 20 height: all four cases fail with "0:00
///     needs 43.0, has 12.0" - the same shape as the skip notice defect, and the
///     clipping check catches it.
///   - the label box given a fixed 300 width: the 420x600 case fails, one label
///     outside the window and "A RenderFlex overflowed by 204 pixels on the
///     right", which is the row outgrowing a narrow window.
///
/// Scoping note: the first draft matched time-shaped text anywhere on the page
/// and found five labels - the three queue rows show their durations in the same
/// shape. The labels are matched inside GxSeekSlider only.
/// A time readout, or the placeholder that stands where the length goes before
/// it is known. Both are the row's labels; a row that draws neither has lost
/// one of the two.
final timeLabel = RegExp(r'^(-?\d+:\d\d|--:--)$');

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
    (const Size(420, 600), GxLang.ar),
  ]) {
    testWidgets('the seek labels fit at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at 2x in ${c.$2.name}', (tester) async {
      GxL10n.lang = c.$2;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(20, 0.01),
          reason: 'the 2x scale never arrived: $arrived for a 10px unit');

      final slider = find.byKey(const ValueKey('seek-slider'));
      expect(slider, findsOneWidget, reason: 'the seek slider is not drawn');
      final sliderRect = tester.getRect(slider);

      // Inside the seek row only: the queue rows carry their own durations in
      // the same shape, and matching those would measure a different control.
      final labels = find
          .descendant(
            of: find.byType(GxSeekSlider),
            matching: find.byWidgetPredicate(
                (w) => w is Text && timeLabel.hasMatch(w.data ?? '')),
          )
          .evaluate()
          .toList();
      final window = Offset.zero & c.$1;
      final outside = <String>[];
      final clipped = <String>[];
      final rects = <Rect>[];
      for (final e in labels) {
        final w = e.widget as Text;
        final r = tester.getRect(find.byWidget(w));
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        rects.add(r);
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('"${w.data}" ${r.left.toStringAsFixed(0)},'
              '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
              '${r.bottom.toStringAsFixed(0)}');
        }
        if (need > rb.size.height + 0.5) {
          clipped.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      final overlaps = <String>[];
      if (rects.length >= 2 && rects[0].overlaps(rects[1])) {
        overlaps.add('the two labels overlap');
      }
      for (final r in rects) {
        if (r.overlaps(sliderRect)) overlaps.add('a label overlaps the slider');
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('seek ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: ${labels.length} labels '
          '[${rects.map((r) => '${r.width.toStringAsFixed(0)}x'
              '${r.height.toStringAsFixed(0)}').join(" ")}], '
          'slider ${sliderRect.width.toStringAsFixed(0)}x'
          '${sliderRect.height.toStringAsFixed(0)}, '
          '${outside.length} outside, ${clipped.length} clipped, '
          '${overlaps.length} overlaps, overflow ${overflow ?? "none"}');

      expect(labels.length, 2,
          reason: 'expected the position and the length, drew '
              '${labels.length}');
      expect(outside, isEmpty,
          reason: 'these labels are outside the window: '
              '${outside.join("; ")}');
      expect(clipped, isEmpty,
          reason: 'these labels are cut off: ${clipped.join("; ")}');
      expect(overlaps, isEmpty, reason: overlaps.join("; "));
      expect(overflow, isNull, reason: 'the seek row overflowed at 2x');
    });
  }

  testWidgets('an unknown length reads as unknown, not as zero', (
    tester,
  ) async {
    // On every track start the right-hand readout used to say 0:00 until mpv
    // answered, which reads as a file with no length rather than as one not
    // measured yet.
    Widget build(Duration duration) => MaterialApp(
          home: Scaffold(
            body: GxSeekSlider(
              position: Duration.zero,
              duration: duration,
              onSeek: (_) {},
              label: (text, preview) => Text(text),
            ),
          ),
        );
    await tester.pumpWidget(build(Duration.zero));
    await tester.pump();
    expect(find.text('--:--'), findsNWidgets(2),
        reason: 'nothing on this row is measured until the length arrives, '
            'so both readouts say so');
    await tester.pumpWidget(build(const Duration(minutes: 3, seconds: 20)));
    await tester.pump();
    expect(find.text('3:20'), findsOneWidget);
    expect(find.text('--:--'), findsNothing);
  });

  testWidgets('an idle player claims no measurement on either side', (
    tester,
  ) async {
    // The left readout used to return zero whenever the length was unknown, so
    // an idle player claimed a position of 0:00 - a measurement that never
    // happened - while the right side honestly said --:--. One rule now covers
    // the row: until the file answers, both sides say --:--.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GxSeekSlider(
            position: const Duration(seconds: 12),
            duration: Duration.zero,
            onSeek: (_) {},
            label: (text, preview) => Text(text),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('--:--'), findsNWidgets(2),
        reason: 'the length is unknown, so no position is claimed either');
    expect(find.text('0:00'), findsNothing,
        reason: 'an idle row is not a measurement of zero');
    expect(find.text('0:12'), findsNothing,
        reason: 'a position with no length beside it is not shown as measured');
  });
}
