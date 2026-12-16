import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The up-next sheet's empty state at a large text setting and at the floor.
///
/// This is the container the empty state's own scroll exists for. The sheet hugs
/// its content, so the empty state is given a box of about 137 tall - and at 2x
/// the icon, the title, the sentence and the repeat button together are taller
/// than that. test/empty_state_fit_test.dart records that a window never makes
/// that scroll live; this is the case that does.
///
/// Threshold, named first: at each case the sheet is inside the window, the
/// title, the sentence and the button are horizontally inside it, a drag to the
/// end leaves the button inside the sheet, nothing overflows, and the state drew
/// its button.
///
/// Then the floor, 360x480 at 2x, and Arabic, which this file never measured at
/// all: the sheet is 270 tall there against 423 at 420x820, the smallest box this
/// state is ever given, and the repeat button starts below the window until the
/// sheet's own scroll brings it in. Nothing found in the state itself: every line
/// is inside its box both ways at the floor in both languages.
///
/// Added with those cases: every line inside its box both ways, which is the shape
/// this project hunts - a line given less height than it needs is cut with nothing
/// reported. Plant: the sentence put in a 10-tall box, which fails all six cases
/// with "these lines are cut by the box they were given", naming the sentence in
/// each language.
Future<void> openEmptySheet(WidgetTester tester, Size size, double scale,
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
  // One track, playing: nothing comes after it, so the sheet offers the repeat
  // that would start the list again.
  final tracks = demoTracks(
    cover: File('test/fixtures/cover.png').readAsBytesSync(),
  ).take(1).toList();
  engine.playlist.add(tracks);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: NowPlayingPage(
        engine: engine,
        changes: ValueNotifier(0),
        position: ValueNotifier(const Duration(seconds: 30)),
        duration: ValueNotifier(const Duration(minutes: 3)),
        palette: modernPalette,
        lyricsLoader: (_) async => null,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('np-up-next')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    // The floor, and Arabic, which this file never measured at all: the sheet
    // hugs its content, so at 360x480 with 2x text it is the smallest box this
    // state is ever given.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(420, 820), 2.0, GxLang.ar),
  ]) {
    testWidgets('the up-next empty state fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in ${c.$3.name}',
        (tester) async {
      await openEmptySheet(tester, c.$1, c.$2, lang: c.$3);

      final sheet = tester.getRect(find.byType(BottomSheet));
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final button = find.byKey(const ValueKey('np-repeat-all'));
      final title = find.text(tr('Nothing queued after this track'));
      final message = find.text(tr('Repeat the list and it starts again.'));
      expect(button, findsOneWidget,
          reason: 'the empty state drew no repeat button, so there is nothing to '
              'act on');
      // ignore: avoid_print
      print('up-next empty ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: sheet ${sheet.top.toStringAsFixed(0)}..'
          '${sheet.bottom.toStringAsFixed(0)} (${sheet.height.toStringAsFixed(0)} '
          'tall), button ${tester.getRect(button).top.toStringAsFixed(0)}..'
          '${tester.getRect(button).bottom.toStringAsFixed(0)}');

      // Every line inside its box both ways: a line given less height than it
      // needs is cut with nothing reported, which is the shape this project
      // hunts - the lyrics hint on the page behind this sheet was exactly that.
      final cut = <String>[];
      for (final e in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(Text))
          .evaluate()) {
        final t = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          cut.add('"${t.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      expect(cut, isEmpty,
          reason: 'these lines are cut by the box they were given: '
              '${cut.join("; ")}');

      for (final f in [title, message]) {
        final r = tester.getRect(f);
        expect(r.left, greaterThanOrEqualTo(sheet.left - 0.5),
            reason: 'a line of the empty state starts off the left of the sheet');
        expect(r.right, lessThanOrEqualTo(sheet.right + 0.5),
            reason: 'a line of the empty state runs ${r.right - sheet.right} px '
                'off the right of the sheet at ${c.$2}x');
      }

      // The button has to be reachable inside the sheet's own box. If there is
      // nothing to scroll, the state is claiming it fits, and the assertions
      // below are what say whether that is true - so the drag is skipped rather
      // than failing on a finder.
      final scroll = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(SingleChildScrollView));
      for (var i = 0; i < 4 && scroll.evaluate().isNotEmpty; i++) {
        await tester.drag(scroll.first, const Offset(0, -120));
        await tester.pumpAndSettle();
      }
      final b = tester.getRect(button);
      // ignore: avoid_print
      print('after the drag: button ${b.top.toStringAsFixed(0)}..'
          '${b.bottom.toStringAsFixed(0)} in a sheet ending at '
          '${sheet.bottom.toStringAsFixed(0)}');
      expect(b.left, greaterThanOrEqualTo(sheet.left - 0.5),
          reason: 'the button starts off the left of the sheet');
      expect(b.right, lessThanOrEqualTo(sheet.right + 0.5),
          reason: 'the button runs ${b.right - sheet.right} px off the right of '
              'the sheet at ${c.$2}x');
      expect(b.top, greaterThanOrEqualTo(sheet.top - 0.5),
          reason: 'the button is ${sheet.top - b.top} px above the sheet');
      expect(b.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
          reason: 'the button is still ${b.bottom - sheet.bottom} px below the '
              'sheet after dragging it to the end, so it cannot be pressed');
      expect(tester.takeException(), isNull,
          reason: 'the up-next empty state overflowed at ${c.$2}x text');
    });
  }
}
