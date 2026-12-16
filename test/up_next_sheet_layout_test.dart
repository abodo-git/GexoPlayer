import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/empty_state.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The up-next sheet's geometry, in both reading directions.
///
/// Two readings of a frame were wrong until these numbers existed: that the
/// header row splits its icon from its label in Arabic (it does not - the glyph
/// at the centre of the frame is the drag handle), and that the empty state
/// sits stranded at the top of a sheet that is taller than its content (it does
/// not - the sheet is the drag handle plus the content, and the space under the
/// last line is the empty state's own padding plus the sheet's).
///
/// Both are asserted from drawn rects, so the next person reads the measurement
/// instead of the picture.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> openEmptySheet(WidgetTester tester, GxLang lang) async {
    GxL10n.lang = lang;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(Duration.zero),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
  }

  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('the header keeps its icon beside its label, ${lang.name}', (
      tester,
    ) async {
      await openEmptySheet(tester, lang);
      final sheetColumn = find
          .descendant(
            of: find.byType(SafeArea).last,
            matching: find.byType(Column),
          )
          .first;
      final label = tester.getRect(find.text(tr('Up next')));
      final icon = tester.getRect(
        find
            .descendant(of: sheetColumn, matching: find.byIcon(Icons.queue_music))
            .first,
      );
      final rtl = GxL10n.rtl;
      final gap = rtl ? label.right - icon.left : icon.right - label.left;
      debugPrint(
        'INK up-next-header @${lang.name}: label=${label.left.toStringAsFixed(1)}'
        '..${label.right.toStringAsFixed(1)} icon=${icon.left.toStringAsFixed(1)}'
        '..${icon.right.toStringAsFixed(1)} gap=${gap.toStringAsFixed(1)} rtl=$rtl',
      );
      expect(
        gap.abs(),
        lessThanOrEqualTo(8),
        reason: 'the icon belongs beside the label at the leading edge, not at '
            'the far end of the row',
      );
      // Leading edge: right in Arabic, left in English. The icon is the first
      // child of the row, so it is the one nearer the edge.
      if (rtl) {
        expect(icon.left, greaterThan(label.right - 1));
      } else {
        expect(icon.right, lessThan(label.left + 1));
      }
    });

    testWidgets('the sheet is its handle plus its content, ${lang.name}', (
      tester,
    ) async {
      await openEmptySheet(tester, lang);
      final sheet = tester.getRect(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Material),
            )
            .first,
      );
      final column = tester.getRect(
        find
            .descendant(
              of: find.byType(SafeArea).last,
              matching: find.byType(Column),
            )
            .first,
      );
      final message = tester.getRect(
        find.text(tr('Add a folder of audio files to fill it.')),
      );
      final below = sheet.bottom - message.bottom;
      // The empty state's own box against the box its last line occupies: if
      // the box is much taller than the text, something inside it is still
      // filling the height it was handed and fill:false only moved the problem
      // down a level.
      final empty = tester.getRect(find.byType(GxEmptyState).last);
      final title = tester.getRect(find.text(tr('Nothing queued yet.')));
      debugPrint(
        'INK up-next-sheet @${lang.name}: sheet=${sheet.height.toStringAsFixed(1)} '
        'handle=${(sheet.height - column.height).toStringAsFixed(1)} '
        'content=${column.height.toStringAsFixed(1)} '
        'belowLastLine=${below.toStringAsFixed(1)}',
      );
      debugPrint(
        'INK up-next-empty @${lang.name}: box=${empty.top.toStringAsFixed(1)}'
        '..${empty.bottom.toStringAsFixed(1)} h=${empty.height.toStringAsFixed(1)} '
        'firstLine=${title.top.toStringAsFixed(1)} '
        'aboveFirstLine=${(title.top - empty.top).toStringAsFixed(1)} '
        'belowLastLine=${(empty.bottom - message.bottom).toStringAsFixed(1)} '
        'textBlock=${(message.bottom - title.top).toStringAsFixed(1)}',
      );
      expect(
        empty.bottom - message.bottom,
        lessThanOrEqualTo(28),
        reason: 'the empty state must end just under its own last line: its '
            'vertical padding is 24',
      );
      // The box is exactly its content, with nothing filling extra height:
      // 24 of padding, a 32px icon, a 12px gap, the two lines, 24 of padding.
      expect(
        title.top - empty.top,
        closeTo(68, 1),
        reason: '24 padding + 32 icon + 12 gap above the first line',
      );
      expect(
        empty.height,
        closeTo(
          (title.top - empty.top) +
              (message.bottom - title.top) +
              (empty.bottom - message.bottom),
          1,
        ),
        reason: 'the empty state box is its content, not the height it was '
            'handed - the thing fill:false was supposed to guarantee',
      );
      expect(
        sheet.bottom,
        closeTo(852, 0.5),
        reason: 'a bottom sheet is anchored to the bottom of the screen',
      );
      expect(
        below,
        lessThanOrEqualTo(40),
        reason: 'the empty state must not leave a blank half under its own last '
            'line: 24px is its padding, 12px the sheet column\'s',
      );
      expect(
        sheet.height - column.height,
        lessThanOrEqualTo(60),
        reason: 'above the content there is only the drag handle',
      );
    });
  }
}
