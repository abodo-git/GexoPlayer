import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The queue's search field at 2x, in the wide split and at the floor.
///
/// The field is a dense TextField with 14-pixel text and a hint that is a whole
/// sentence. At 2x the text is 28 and the hint is twice as wide; in the wide
/// layout the field sits in the right-hand column, which is 820 wide before its
/// own padding. A dense field is where a fixed height would cut the text without
/// the page ever overflowing.
///
/// Thresholds, named first, in every case:
///   - the search button opens the field, and typing fills it;
///   - the field is inside the window, and inside the right column in the wide
///     layout;
///   - the field's height is at least what its own 14-pixel text needs at this
///     scale - 14 * 1.2 * scale, the line box Flutter gives a font;
///   - typing a long query does not change that height, and nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 1200x800 and 900x620, English and Arabic, all at 2x: the field is
/// 796 wide in the split and 876 at the floor, 66 tall (67 in Arabic) against the
/// 42 its own editable box needs, clear of the cover pane in both directions - in
/// Arabic the queue's column is the left one, so a fixed x would have called the
/// mirrored layout wrong - and typing a long query does not change its height.
///
/// One plant: the field's own text set to 40 instead of 14. At 900x620 both
/// languages fail with "A RenderFlex overflowed by 20 pixels on the bottom" (22 in
/// Arabic) - the field grows to 144 and the page has nowhere to put it. At
/// 1200x800 the field grows and still fits, so the height check does not fire
/// there: a dense TextField follows its text, and that check is a guard against a
/// fixed-height wrapper rather than against a larger font. The file says so
/// instead of claiming the plant proved it.

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(1200, 800), GxLang.ar),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
  ]) {
    testWidgets('the search field holds its text at ${c.$1.width.toInt()}x'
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

      final opener = find.byTooltip(tr('Search (Ctrl+F)'));
      expect(opener, findsOneWidget,
          reason: 'the header has no search button at this width');
      await tester.tap(opener);
      await tester.pumpAndSettle();

      final field = find.byType(TextField);
      expect(field, findsOneWidget, reason: 'the search field did not open');
      final before = tester.getRect(field);
      final window = Offset.zero & c.$1;

      // The wide layout puts the field in the queue's column, and in Arabic
      // that column is the left one: the layout mirrors, so a fixed x would
      // measure the English arrangement and call the Arabic one wrong. The
      // pane's own rect is what the field must stay out of.
      final panes = find
          .byWidgetPredicate((w) => w is SizedBox && w.width == 380)
          .evaluate();
      final paneRect = panes.isEmpty
          ? null
          : tester.getRect(find.byWidget(panes.first.widget));
      final inRightColumn = paneRect == null || !before.overlaps(paneRect);

      await tester.enterText(field, 'a query long enough to need the room');
      await tester.pumpAndSettle();
      final after = tester.getRect(field);

      // What the field's own text needs, measured on the field's editable box
      // rather than assumed from its declared size: the declared size is the
      // thing a regression would change.
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      expect(editable, findsOneWidget,
          reason: 'the field has no editable box to measure');
      final erb = tester.renderObject<RenderBox>(editable.first);
      final needed = erb.getMaxIntrinsicHeight(erb.size.width);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('search ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: field ${before.width.toStringAsFixed(0)}x'
          '${before.height.toStringAsFixed(1)} at x '
          '${before.left.toStringAsFixed(0)}, after typing '
          '${after.height.toStringAsFixed(1)}, needs ${needed.toStringAsFixed(1)}, '
          'clear of the pane $inRightColumn, overflow ${overflow ?? "none"}');

      expect(inRightColumn, isTrue,
          reason: 'the field overlaps the wide layout\'s pane: $before against '
              '$paneRect');
      expect(before.left, greaterThanOrEqualTo(window.left - 0.5));
      expect(before.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the field is wider than the window: $before');
      expect(before.height, greaterThanOrEqualTo(needed),
          reason: 'the field is ${before.height} tall, under the '
              '${needed.toStringAsFixed(1)} its own text needs at 2x');
      expect(after.height, closeTo(before.height, 0.5),
          reason: 'typing changed the field height: ${before.height} -> '
              '${after.height}');
      expect(overflow, isNull, reason: 'the page overflowed at 2x');
    });
  }
}
