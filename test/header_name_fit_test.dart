import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The header's name at 2x.
///
/// The header declares a rule about its own name: the wordmark is painted at its
/// own size or not at all, and when the row runs out of width it gives up the
/// name, then the search button, then the brand mark - never a smaller type
/// size. That rule was written after a FittedBox took the name to 7.18px. A
/// rule like that is only worth what it is measured at, and nothing measures the
/// name at a large text setting, where it is twice as wide.
///
/// Thresholds, named first, in every case:
///   - if the name is drawn at all, it is drawn at its own width: its box is as
///     wide as the line needs, so it is not squeezed or ellipsized;
///   - the header's controls are inside the window, and nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 1200x800 and 900x620, English and Arabic, all at 2x: the name is
/// drawn in every case, at its own width - 168.7 needed, 168.7 given - in a
/// header 61 tall, with no overflow. So at the sizes the app allows the rule
/// holds and this is a guard.
///
/// Then the sizes where the header has the least room, 420x820 and the floor
/// 360x480, at 2x in both languages: the name is given up, as the rule says it
/// should be, and nothing is squeezed, nothing overflows, and every control the
/// header kept is inside it - so giving everything up is enough at the floor.
/// Four more cases, nothing found.
///
/// Two plants, both confirmed to fail:
///   - the name put in a 40-wide box, which is what a squeeze looks like. All
///     four wide cases fail with "the name is 40.0 wide but needs 168.7", which
///     is the failure the FittedBox caused before the rule existed.
///   - the window buttons raised from 32 to 80, taller than the header itself.
///     Four cases fail: the 360 cases name the control outside the header
///     (GxIconButton at 337..381 in a 360-wide window) and report the overflow,
///     which is the point - the containment check measures where the control
///     sits, not just that it exists.
///
/// A first draft also measured an up-next line here; the player page does not
/// draw one, so that check found nothing and was removed rather than kept as an
/// assertion that can never fail. The up-next line lives on the now-playing page
/// and is measured there.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, GxLang)>[
    (const Size(1200, 800), GxLang.en),
    (const Size(1200, 800), GxLang.ar),
    (const Size(900, 620), GxLang.en),
    (const Size(900, 620), GxLang.ar),
    // The sizes where the header has the least room: on a phone, and at the floor.
    // The rule is that it gives up the name, then the search button, then the brand
    // mark - so these are the cases that decide whether giving everything up is
    // enough.
    (const Size(420, 820), GxLang.en),
    (const Size(420, 820), GxLang.ar),
    (const Size(360, 480), GxLang.en),
    (const Size(360, 480), GxLang.ar),
    // And the short axis at a width between those two, where the header has 60
    // more pixels than the floor and no more height.
    (const Size(420, 480), GxLang.en),
    (const Size(420, 480), GxLang.ar),
  ]) {
    testWidgets('the header name holds its width at ${c.$1.width.toInt()}x'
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

      final header = find.byKey(const ValueKey('player-header'));
      expect(header, findsOneWidget, reason: 'the header is not drawn');
      final headerRect = tester.getRect(header);
      final window = Offset.zero & c.$1;

      final squeezed = <String>[];
      var nameShown = false;
      final name = find.descendant(
        of: header,
        matching: find.text('GexoPlayer'),
      );
      if (name.evaluate().isNotEmpty) {
        nameShown = true;
        final rb = tester.renderObject<RenderBox>(name.first);
        final need = rb.getMaxIntrinsicWidth(double.infinity);
        if (rb.size.width < need - 0.5) {
          squeezed.add('the name is ${rb.size.width.toStringAsFixed(1)} wide '
              'but needs ${need.toStringAsFixed(1)}');
        }
      }

      final overflow = tester.takeException();
      // ignore: avoid_print
      print('header ${c.$1.width.toInt()}x${c.$1.height.toInt()} at 2x '
          '${c.$2.name}: header ${headerRect.height.toStringAsFixed(0)} tall, '
          'name ${nameShown ? "drawn" : "given up"}, '
          '${squeezed.length} squeezed, overflow ${overflow ?? "none"}');

      expect(headerRect.left, greaterThanOrEqualTo(window.left - 0.5));
      expect(headerRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the header is wider than the window');
      expect(squeezed, isEmpty,
          reason: 'the header name was shrunk instead of given up: '
              '${squeezed.join("; ")}');
      // Whatever the header gave up, the controls it kept have to be inside it:
      // a window button half outside the header is a control a thumb cannot hit.
      final outside = <String>[];
      for (final e in find
          .descendant(
              of: header,
              matching: find.byWidgetPredicate(
                  (w) => w is IconButton || w is InkWell))
          .evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.isEmpty) continue;
        if (r.left < headerRect.left - 0.5 ||
            r.right > headerRect.right + 0.5 ||
            r.top < headerRect.top - 0.5 ||
            r.bottom > headerRect.bottom + 0.5) {
          outside.add('${e.widget.runtimeType} ${r.left.toStringAsFixed(0)},'
              '${r.top.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)},'
              '${r.bottom.toStringAsFixed(0)}');
        }
      }
      expect(outside, isEmpty,
          reason: 'these header controls are outside the header at 2x in '
              '${c.$2.name}: ${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the header overflowed at 2x in ${c.$2.name}');
    });
  }
}
