import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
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
///
/// Added later, and it found something: every line inside the box it was given,
/// both ways, and the up-next line drawn and inside the window when the queue has
/// a next track. At the floor with 2x text the lyrics band's hint - "No lyrics
/// found / (add a .lrc file next to the track)" - was given 47 pixels where it
/// needed 68 in English and 46 where it needed 70 in Arabic, and was cut with
/// nothing reported. The band now measures the hint against the room it has: both
/// lines when they fit, the first line and an ellipsis when they do not.
///
/// Plant: the hint put back to always drawing both lines - three cases fail with
/// "these lines are cut by the box they were given", naming the hint in each
/// language. So the cut check reads the rendered line and not the widget.
Future<void> open(WidgetTester tester, Size size, double scale,
    {GxLang lang = GxLang.en, GxLibrary? library}) async {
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
        library: library,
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
    // Short rather than narrow, which is the axis nothing here had swept: a
    // window as wide as a laptop and as short as a phone, where the cover, the
    // band and the transport all want height at once. The third number is the
    // rule's own output at each of them, recorded rather than inferred.
    (const Size(420, 480), 2.0, 0.0, GxLang.en),
    (const Size(420, 480), 2.0, 0.0, GxLang.ar),
    (const Size(360, 600), 2.0, 80.0, GxLang.en),
    (const Size(1200, 480), 2.0, 0.0, GxLang.en),
    (const Size(1200, 480), 2.0, 0.0, GxLang.ar),
    (const Size(420, 480), 1.0, 80.0, GxLang.en),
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
      // Every line inside the box it was given, both ways. A control inside the
      // window is not the same as a line that is fully drawn: a Text given less
      // height than it needs is cut with nothing reported, and the up-next line
      // was exactly that once at this size.
      final cut = <String>[];
      for (final e in find
          .descendant(
              of: find.byType(NowPlayingPage), matching: find.byType(Text))
          .evaluate()) {
        final t = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          cut.add('"${t.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      final nextLine = find.byKey(const ValueKey('np-next-line'));
      final nextRect =
          nextLine.evaluate().isEmpty ? null : tester.getRect(nextLine);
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
      expect(cut, isEmpty,
          reason: 'these lines are cut by the box they were given: '
              '${cut.join("; ")}');
      // The queue has a next track, so the line that says so is part of what the
      // page owes at this size - drawn, and inside the window.
      expect(nextRect, isNotNull,
          reason: 'the up-next line is not drawn with a next track in the queue');
      expect(nextRect!.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the up-next line ends ${nextRect.bottom - window.bottom} px '
              'below the window');
      expect(overflow, isNull,
          reason: 'the page overflowed at ${c.$2}x text');
    });
  }

  // Short rather than narrow, with the page in the state the app actually shows:
  // a library, so the track actions row is drawn above the band. That row is what
  // makes these cases different from the ones above, and it is what the first
  // version of this sweep missed - without it the band had room to spare.
  //
  // The order this asks about, named before anything is measured, and corrected
  // once against the code: the gap under the transport goes first (10 to 4), then
  // the lyrics band, which may reach zero, then the cover down to its own 80 floor
  // - and below that floor only when the window cannot pay for it. The transport,
  // the seek row and the title never give way. So a cover on screen is never a
  // sliver: it is either 0 or at least its floor, and the band is the part that
  // pays for it.
  //
  // Measured at 420x480, 360x600 and 1200x480 at 2x, English and Arabic, with the
  // library on the page: the cover is 0, 80 and 0, the band is 3, 37 and 3 px
  // tall, and on the 3 px ones the hint was drawn into them - three pixels of a
  // 34-pixel line - until the band learned to say nothing there.
  //
  // Plant: the one-line check removed again, and every short case fails with
  // "these lines are cut by the box they were given", naming the hint.
  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 480), 2.0, GxLang.en),
    (const Size(420, 480), 2.0, GxLang.ar),
    (const Size(360, 600), 2.0, GxLang.en),
    (const Size(1200, 480), 2.0, GxLang.en),
    (const Size(1200, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('now playing with a library on a short window at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x in '
        '${c.$3 == GxLang.ar ? "ar" : "en"}', (tester) async {
      await open(tester, c.$1, c.$2, lang: c.$3, library: GxLibrary());
      final window = Offset.zero & c.$1;
      final band = tester.getRect(find.byKey(const ValueKey('np-lyrics-band')));
      final cover = tester.getSize(find.byKey(const ValueKey('np-cover')));
      final play = tester.getRect(find.byTooltip(tr('Play')));
      final seek = tester.getRect(find.byKey(const ValueKey('np-seek-slider')));
      // ignore: avoid_print
      print('short ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
          '${c.$3 == GxLang.ar ? "ar" : "en"}: cover '
          '${cover.width.toStringAsFixed(0)}, band ${band.top.toStringAsFixed(0)}..'
          '${band.bottom.toStringAsFixed(0)} (${band.height.toStringAsFixed(0)}), '
          'play ${play.top.toStringAsFixed(0)}..'
          '${play.bottom.toStringAsFixed(0)}, seek '
          '${seek.top.toStringAsFixed(0)}..${seek.bottom.toStringAsFixed(0)}');

      // The rows that never give way, first: if one of these is out, nothing else
      // in this case is worth reading.
      for (final (name, r) in [
        ('the transport', play),
        ('the seek row', seek),
        ('the lyrics band', band),
      ]) {
        expect(r.top, greaterThanOrEqualTo(window.top - 0.5),
            reason: '$name starts ${window.top - r.top} px above the window');
        expect(r.bottom, lessThanOrEqualTo(window.bottom + 0.5),
            reason: '$name ends ${r.bottom - window.bottom} px below the window '
                'at ${c.$2}x');
      }
      expect(play.width, greaterThanOrEqualTo(44.0),
          reason: 'the play button is ${play.width} wide, under the 44 floor');
      expect(play.height, greaterThanOrEqualTo(44.0),
          reason: 'the play button is ${play.height} tall, under the 44 floor');

      // The order's own consequence: the cover is either gone or at its floor.
      // A cover of 25 - what the budget alone would give on a short window - is
      // the sliver this rule exists to prevent.
      expect(cover.width == 0 || cover.width >= 79.5, isTrue,
          reason: 'the cover is ${cover.width} wide, between nothing and its own '
              '80 floor');

      // And no slivers: every line the page draws is inside the box it was given,
      // which is what a 3 px band broke. The hint is a Text like any other, so
      // the page-wide check below is the one that has to hold.
      final cut = <String>[];
      for (final e in find
          .descendant(
              of: find.byType(NowPlayingPage), matching: find.byType(Text))
          .evaluate()) {
        final t = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final rect = tester.getRect(find.byWidget(e.widget));
        if (rect.isEmpty) continue;
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          cut.add('"${(t.data ?? "").replaceAll("\n", " ")}" needs '
              '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
        }
      }
      expect(cut, isEmpty,
          reason: 'these lines are cut by the box they were given at ${c.$2}x: '
              '${cut.join("; ")}');
      expect(tester.takeException(), isNull,
          reason: 'the page overflowed on a short window at ${c.$2}x');
    });
  }
}
