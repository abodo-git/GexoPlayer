import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The lyric lines at a large text setting, in both languages.
///
/// Then the floor, 360x480 at 2x in both languages, and what it found: the band
/// was scrolling to the sung line with a whole line of bias, so the sung line sat
/// above the middle of the band everywhere - visible but high on a roomy window,
/// and at the floor, where the band is 47 tall and a line is 49, entirely above
/// it. The band showed the line after the one being sung. Fixed in the page: the
/// scroll centres the line's own middle on the viewport's middle, which is half a
/// line. Measured after: at 420x820 at 2x the sung line is 577..626 in a band of
/// 531..672 (centred, three lines around it), and at the floor it is 290..339 in a
/// band of 291..338 - one line, the sung one, centred. Plant: the half line put
/// back to a whole one fails both floor cases with "the line being sung sits above
/// the band".
///
/// The band is a list with a fixed line extent of 38 pixels, and the line that is
/// being sung is drawn larger and bold than the others - 17 against 14. Both of
/// those numbers were fixed, so at 2x the text doubled inside a row that did not.
/// A line taller than its row is cut, and the band is the part of this screen a
/// person is actually reading.
///
/// This test found that: at 2x the four lines around the current one needed 40
/// pixels in a 38 pixel row and the current line needed 49, so every line on the
/// screen was clipped. The band now measures the line it draws boldest, at the
/// ambient text setting and with no scaling, and grows the row by the difference:
/// the row keeps the air it had at the default size instead of gaining a second
/// copy of it. Measured after the fix, 420x820 at 2x: lines [40/49/40/40], none
/// squeezed. At 1x the same rows come out [20/20/24/20/20] in a 38 pixel row, which
/// is why the default size never showed the defect and why the 1x case cannot
/// detect it.
///
/// The row height has to stay bit-identical at 1x: the first version added a fixed
/// 14 pixels of air to a measured line and moved every row by a third of a pixel,
/// and the band's fade ramp test failed on it - the ramp was still a ramp, but the
/// rows it sampled had shifted. That test passes here unchanged.
///
/// Planted, and it fired: put the fixed extent back and the 2x cases report four
/// squeezed lines, naming 40 and 49 against 38. The 1x case still passes under the
/// plant - it is the control that shows the old extent was right at the default
/// size, not a second chance to catch the bug.
///
/// Thresholds, named first, in every case: at least two lines are drawn (two, not
/// three: at 2x each row is taller, so the same band holds fewer lines and a floor
/// of three would fail on the large text rather than on a defect), every line
/// needs no more height than the row it is given, every line is horizontally
/// inside the band, the band is inside the window, and nothing overflows.
///
/// The scale arrives from the platform dispatcher, and the Arabic cases guard the
/// two ways they could measure the wrong thing: the band has to come out RTL and
/// the lines have to come out in Arabic. The direction is read on a line, not on
/// the page.
const _lrc =
    '[ti:ساعة زرقاء]\n[00:00.00]Streetlights hum along the shore\n'
    '[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]I hold the colour of the evening\n'
    '[00:15.00]Before it leaves from here\n'
    '[00:20.00]And the long road home is a song\n';

const _lrcAr =
    '[ti:ساعة زرقاء]\n[00:00.00]أضواء الشوارع تهمس على الشاطئ\n'
    '[00:05.00]الأمواج تحفظ الوقت على الرصيف\n'
    '[00:10.00]أمسك لون المساء\n'
    '[00:15.00]قبل أن يغيب من هنا\n'
    '[00:20.00]والطريق الطويل إلى البيت أغنية\n';

Future<void> open(WidgetTester tester, Size size, double scale, GxLang lang,
    {bool arabicLyrics = false}) async {
  GxL10n.lang = lang;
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
  // No cover: the page decodes an accent colour from one, and that decode does
  // not complete inside a widget test's pump, which left the band on "No lyrics
  // found" and this file measuring zero lines until the cover was dropped.
  engine.playlist.add(demoTracks());
  // A queue with no index has no current track, and the band then has nothing to
  // read: the page drew "No lyrics found" and the first version of this file
  // measured zero lines.
  await engine.playIndex(0);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: NowPlayingPage(
      engine: engine,
      changes: ValueNotifier(0),
      // The third line, so one line is the one being sung and the others are not.
      position: ValueNotifier(const Duration(seconds: 11)),
      duration: ValueNotifier(const Duration(minutes: 3)),
      palette: modernPalette,
      lyricsLoader: (_) async => GxLyrics.parse(arabicLyrics ? _lrcAr : _lrc),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(900, 620), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
    // The floor, both languages: the band is the first thing the page gives up
    // height to, so this is the smallest box a lyric line is ever drawn in.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the lyric lines fit at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x in $lang', (tester) async {
      await open(tester, c.$1, c.$2, c.$3, arabicLyrics: c.$3 == GxLang.ar);

      final lines = find.descendant(
        of: find.byType(NowPlayingPage),
        matching: find.byWidgetPredicate((w) =>
            w is Text &&
            (w.data == 'Streetlights hum along the shore' ||
                w.data == 'Waves keep time on the empty pier' ||
                w.data == 'I hold the colour of the evening' ||
                w.data == 'Before it leaves from here' ||
                w.data == 'And the long road home is a song' ||
                w.data == 'أضواء الشوارع تهمس على الشاطئ' ||
                w.data == 'الأمواج تحفظ الوقت على الرصيف' ||
                w.data == 'أمسك لون المساء' ||
                w.data == 'قبل أن يغيب من هنا' ||
                w.data == 'والطريق الطويل إلى البيت أغنية')),
      );
      final drawn = lines.evaluate().length;
      final squeezed = <String>[];
      final outside = <String>[];
      final heights = <String>[];
      for (final e in lines.evaluate()) {
        final w = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        heights.add(r.height.toStringAsFixed(0));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
        if (r.left < -0.5 || r.right > c.$1.width + 0.5) {
          outside.add('"${w.data}" ${r.left.toStringAsFixed(1)}..'
              '${r.right.toStringAsFixed(1)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('lyrics ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
          '$lang: $drawn lines [${heights.join("/")}], ${squeezed.length} '
          'squeezed, overflow ${overflow ?? "none"}');

      if (c.$3 == GxLang.ar) {
        expect(
            Directionality.of(tester.element(lines.first)), TextDirection.rtl,
            reason: 'the band is LTR in Arabic, so this case measures the '
                'English one');
      }
      // Two at 2x on a roomy window, not three: each row is taller, so the same
      // band holds fewer lines. At the floor the band is 47 tall and a line is 49,
      // so one line is all there can be - and the assertion below says it is the
      // line being sung, which is what makes one line enough.
      final wanted = c.$1.height <= 480 ? 1 : 2;
      expect(drawn, greaterThanOrEqualTo(wanted),
          reason: 'only $drawn lyric lines were drawn');
      expect(outside, isEmpty,
          reason: 'these lines run outside the window: ${outside.join("; ")}');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');

      // The line being sung is the tall one, and the band has to have scrolled to
      // it: a band that fits two lines but shows the wrong two is a band the
      // person cannot follow. Measured against the band's own viewport, at every
      // size, so the floor is where this is tightest.
      // The band is the list the lyric lines are in, found through them: the
      // page has another list (the up-next one) and taking "the last ListView"
      // picked whichever the tree happened to put last.
      final band = tester.getRect(find
          .ancestor(of: lines.first, matching: find.byType(ListView))
          .first);
      Rect? active;
      for (final e in lines.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (active == null || r.height > active.height) active = r;
      }
      // ignore: avoid_print
      print('  band ${band.top.toStringAsFixed(0)}..'
          '${band.bottom.toStringAsFixed(0)}, sung line '
          '${active!.top.toStringAsFixed(0)}..${active.bottom.toStringAsFixed(0)}');
      // Half in, not wholly in: the band fades its edges on purpose and a line
      // can come to rest part way out of the viewport, which the page's own
      // comment records. What must not happen is the sung line being off the band
      // altogether, which is a band the person cannot follow.
      expect(active.center.dy, greaterThanOrEqualTo(band.top),
          reason: 'the line being sung sits above the band');
      expect(active.center.dy, lessThanOrEqualTo(band.bottom),
          reason: 'the line being sung sits below the band');
      expect(overflow, isNull, reason: 'the page overflowed at ${c.$2}x');
    });
  }
}
