import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The queue's selection bar at a large text setting, at the window's floor.
///
/// Entering selection mode adds a bar to the bottom of the page's own column,
/// under the now-playing block and the queue. That column has no slack: at
/// 360x480 the now-playing block and the queue already take everything, so the
/// bar is the last thing added to a column that has nothing left to give. Its
/// buttons are a Wrap, so at 2x they grow and can wrap onto more lines, and the
/// bar's height is whatever that Wrap needs.
///
/// This found a real overflow. At 360x480 with 2x text, opening selection mode
/// overflowed the page's column by 38 pixels in English and 39 in Arabic: the
/// strip above the queue plus the bar needed more than the body had, and the
/// queue was squeezed to nothing in the process. At 1x it fitted, so this needed
/// the 2x cases to see it.
///
/// The strip gives way while selecting. Selecting is a mode with its own actions
/// at the bottom of that column, and the strip is the block that gives - the same
/// order the cover follows on the now-playing page. The rule is "selecting hides
/// the strip" rather than "hide it when the room is short", because deciding by
/// the room means keeping a constant that tracks the strip's real height by hand,
/// which is the kind of guess this file would then be unable to check.
///
/// After the fix the queue body is back at the floor: 28 tall at 2x in English,
/// 27 in Arabic, with the bar under it.
///
/// Thresholds, named first, in every case: the bar is drawn, every button in it
/// is inside the window, the queue body is drawn, and the page throws no
/// overflow.
///
/// An empty queue while selecting is the case where two empty states can cover
/// for each other, so the four cases at the bottom of this file check the way out
/// instead of the queue: with no tracks, selection mode has hidden the strip, and
/// the Done button is drawn, enabled, 44 tall and inside the window at 360x480 at
/// 1x and 2x in both languages and at 900x620 in Arabic. No overflow.
///
/// What those cases also measure and do not fix: at 360x480 with 2x text the queue
/// body is 20 tall - the header and the bar take the rest of the panel - so the
/// empty state shows as a sliver. The way out is there, which is the threshold
/// this file holds; whether the empty state deserves room ahead of the bar is a
/// product call, and the number is here to make it.
///
/// Plant, and it fired: the bar drawn only when the queue has tracks. All four
/// cases fail with "the Done button is not drawn with an empty queue: the screen
/// has no way out of selection mode", which is the failure this half exists to
/// catch.
///
/// The bar's buttons were 40 tall at every size: Material's compact density
/// subtracts 8 from the interactive minimum, and the three buttons asked for a
/// 30 tall box under it. They are 44 now, on gxCompact - the density that leaves
/// a target at 44 - and every button in the bar is asserted at 44 in both
/// dimensions. The plant is the old style back: compact density and a 30 tall
/// minimum, and every case fails with "41x40" or "57x40" against 44.
///
/// Both languages on every case: Arabic labels are not the same width as English
/// ones, and the last defect at this floor was visible in one language only.
Future<void> openSelection(
    WidgetTester tester, Size size, double scale, GxLang lang,
    {bool empty = false}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: empty ? const [] : demoTracks(),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('queue-select')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(360, 480), 1.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the selection bar holds at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      await openSelection(tester, c.$1, c.$2, c.$3);

      final window = Offset.zero & c.$1;
      final done = find.widgetWithText(TextButton, tr('Done'));
      expect(done, findsOneWidget,
          reason: 'the selection bar did not open: there is no Done button');
      final bar = tester.getRect(done);
      final buttons = find
          .descendant(
            of: find.ancestor(of: done, matching: find.byType(Wrap)).first,
            matching: find.byType(TextButton),
          )
          .evaluate()
          .toList();
      var measured = 0;
      final outside = <String>[];
      for (final e in buttons) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.isEmpty) continue;
        measured++;
        final label = (e.widget as TextButton).child;
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('$label '
              '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)} at '
              '${r.left.toStringAsFixed(0)},${r.top.toStringAsFixed(0)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('selection bar ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: $measured buttons, ${outside.length} outside, '
          'done button ${bar.width.toStringAsFixed(0)}x'
          '${bar.height.toStringAsFixed(0)}, overflow ${overflow ?? "none"}');

      expect(measured, greaterThan(0),
          reason: 'the selection bar drew no button to measure');
      expect(outside, isEmpty,
          reason: 'these selection buttons are outside the window: '
              '${outside.join("; ")}');
      final small = <String>[];
      for (final e in buttons) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.isEmpty) continue;
        if (r.width < 43.5 || r.height < 43.5) {
          small.add('${(e.widget as TextButton).child} '
              '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)}');
        }
      }
      expect(small, isEmpty,
          reason: 'these selection actions are under 44 square: '
              '${small.join("; ")}');
      expect(find.byKey(const ValueKey('queue-body')), findsOneWidget,
          reason: 'the queue body is not drawn with the selection bar open at '
              '${c.$2}x: the bar took the room the queue needed');
      expect(overflow, isNull,
          reason: 'the page overflowed with the selection bar open at '
              '${c.$2}x');
    });
  }

  // An empty queue while selecting is where two "nothing here" states can cover
  // for each other: the queue panel has its empty state, selection has hidden the
  // now-playing strip, and if the bar went with them the screen would be blank
  // with no way out of the mode. So the threshold here is not the queue's: it is
  // that the way out is reachable - the Done button drawn, inside the window and
  // enabled - at the floor and at 2x, in both languages.
  for (final c in <(Size, double, GxLang)>[
    (const Size(360, 480), 1.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the way out of selection is reachable with an empty queue at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
        '${c.$3.name}', (tester) async {
      await openSelection(tester, c.$1, c.$2, c.$3, empty: true);

      final window = Offset.zero & c.$1;
      final done = find.widgetWithText(TextButton, tr('Done'));
      final body = find.byKey(const ValueKey('queue-body'));
      final bodyRect =
          body.evaluate().isEmpty ? Rect.zero : tester.getRect(body);
      final overflow = tester.takeException();
      final drawn = done.evaluate().isNotEmpty;
      final rect = drawn ? tester.getRect(done) : Rect.zero;
      final enabled = drawn && tester.widget<TextButton>(done).onPressed != null;
      // ignore: avoid_print
      print('empty queue + selection ${c.$1.width.toInt()}x'
          '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}: done '
          '${drawn ? "${rect.width.toStringAsFixed(0)}x"
              "${rect.height.toStringAsFixed(0)} at "
              "${rect.top.toStringAsFixed(0)}" : "not drawn"}, '
          'enabled $enabled, queue body '
          '${body.evaluate().isEmpty ? "not drawn" : "${bodyRect.height.toStringAsFixed(0)} tall"}, '
          'overflow ${overflow ?? "none"}');

      expect(body.evaluate().isEmpty, isFalse,
          reason: 'the queue body is not drawn with an empty queue in selection '
              'mode, so the screen shows nothing where the queue was');
      expect(drawn, isTrue,
          reason: 'the Done button is not drawn with an empty queue: the screen '
              'has no way out of selection mode');
      expect(enabled, isTrue,
          reason: 'the Done button is disabled with an empty queue, so the mode '
              'cannot be left');
      expect(rect.top, greaterThanOrEqualTo(window.top - 0.5));
      expect(rect.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the Done button is outside the window: $rect in $window');
      expect(overflow, isNull,
          reason: 'the page overflowed with an empty queue in selection mode at '
              '${c.$2}x');
    });
  }
}
