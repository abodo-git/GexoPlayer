import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A queue row whose file is missing, at 2x, in the wide split and at the full
/// floor, in both languages.
///
/// The row says two things at once: the name, struck through because the file is
/// gone, and the words that say why. They are two pieces on purpose - a Latin
/// name and an Arabic marker in one string resolve their own order and one
/// strike runs through both - so the name is the flexible part and the marker is
/// not. At 2x the marker is twice as wide, and the name is a long one.
///
/// Thresholds, named first, in every case:
///   - the row exists, the name carries the strike, and the marker is drawn;
///   - both pieces are fully inside the row and inside the window - the marker
///     cannot be pushed off the end, and the name cannot be cut where it is
///     drawn rather than ellipsized;
///   - the row keeps its 44-pixel minimum;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Two plants, and what each proved:
///   - the marker given a fixed 700 width: all four cases fail with "A
///     RenderFlex overflowed" - 134 pixels in the wide split, 54 at the floor -
///     and in Arabic the name itself is pushed outside the row. The overflow
///     check and the inside-the-row check are both live.
///   - the strike removed from the name: all four cases fail on "the name is not
///     struck through", which is the mark this row exists to carry.
///
/// The 44-pixel assertion has no plant here: at 2x the row is 55 tall because
/// the text sets the height, so lowering the minimum would not move it.
GxTrack missing(String path, String title) => GxTrack(path, title)
  ..duration = const Duration(seconds: 60)
  ..metaLoaded = true
  ..missing = true;

const String longName =
    'An Unnecessarily Long Track Name That Runs Past The Column It Sits In';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(1200, 800), GxLang.ar),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
  ]) {
    testWidgets('a missing track row holds at ${c.$1.width.toInt()}x'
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
          initialTracks: [
            missing('/m/gone.mp3', longName),
            ...demoTracks(),
          ],
          frame: FakeFramePort(),
        ),
      ));
      await tester.pumpAndSettle();

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(20, 0.01),
          reason: 'the 2x scale never arrived: $arrived for a 10px unit');

      final row = find.ancestor(
        of: find.textContaining(tr('(file missing)')),
        matching: find.byType(ListTile),
      );
      expect(row, findsOneWidget,
          reason: 'the missing row is not drawn');

      final name = find.descendant(of: row, matching: find.text(longName));
      expect(name, findsOneWidget, reason: 'the name is not in the row');
      expect(tester.widget<Text>(name).style?.decoration,
          TextDecoration.lineThrough,
          reason: 'the name is not struck through');

      final rowRect = tester.getRect(row);
      final window = Offset.zero & c.$1;
      final pieces = find
          .descendant(of: row, matching: find.byType(Text))
          .evaluate()
          .toList();
      final outside = <String>[];
      for (final e in pieces) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.height <= 0) continue;
        if (r.left < rowRect.left - 0.5 ||
            r.right > rowRect.right + 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < rowRect.top - 0.5 ||
            r.bottom > rowRect.bottom + 0.5) {
          outside.add('"${(e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText()}" '
              '${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}..'
              '${r.right.toStringAsFixed(0)},${r.bottom.toStringAsFixed(0)} '
              'in a row ${rowRect.left.toStringAsFixed(0)},'
              '${rowRect.top.toStringAsFixed(0)}..'
              '${rowRect.right.toStringAsFixed(0)},'
              '${rowRect.bottom.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('missing row ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: row ${rowRect.height.toStringAsFixed(1)} tall, '
          '${pieces.length} texts, ${outside.length} outside, '
          'overflow ${overflow ?? "none"}');

      expect(pieces, isNotEmpty, reason: 'the row drew no text');
      expect(outside, isEmpty,
          reason: 'these pieces left the row: ${outside.join("; ")}');
      expect(rowRect.height, greaterThanOrEqualTo(44),
          reason: 'the row is ${rowRect.height} tall, under the 44 a thumb '
              'target needs');
      expect(overflow, isNull,
          reason: 'the page overflowed with a missing row at 2x');
    });
  }
}
