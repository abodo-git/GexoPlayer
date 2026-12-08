// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Keyboard focus has to be visible.
///
/// Measured off the pixels before this ring existed: the framework's own focus
/// tint painted 1.28-1.40:1 against the surface under it, on every palette -
/// a third of the 3:1 this app already asks of a meaningful graphic
/// (quietTone: 4.5:1 for text, 3:1 for a graphic). A keyboard user could not
/// see where the focus was. So the ring's contrast is held to that same 3:1,
/// per palette and per surface, and the ring is checked to be drawn around the
/// control that actually has focus.
void main() {
  setUpAll(loadTestFonts);

  test('every palette and accent draws a ring that clears 3:1', () {
    final palettes = [
      classicPalette,
      modernPalette,
      oceanPalette,
      sunsetPalette,
      forestPalette,
      lightPalette,
    ];
    for (final base in palettes) {
      for (final accent in [null, ...accentChoices]) {
        final p = accent == null ? base : base.withAccent(Color(accent));
        final ring = p.focusRing;
        for (final surface in p.surfacesForFocus) {
          final ratio = contrastRatio(ring, surface);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason: '${p.name} accent ${p.accent.toARGB32().toRadixString(16)}: '
                'ring $ring on $surface is ${ratio.toStringAsFixed(2)}:1, '
                'needs 3:1',
          );
        }
      }
    }
  });

  test('the control: a weak ring fails the same check', () {
    // Material's default: 12% of the text colour over the surface, which is
    // what was measured at 1.28-1.40:1 on the real pixels.
    final p = classicPalette;
    final weak = Color.alphaBlend(
      p.text.withValues(alpha: 0.12),
      p.panelBg,
    );
    final ratio = contrastRatio(weak, p.panelBg);
    expect(
      ratio,
      lessThan(3.0),
      reason: 'the control is not weak enough to prove the check '
          '(${ratio.toStringAsFixed(2)}:1)',
    );
  });

  testWidgets('the ring is drawn around the control that has focus', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTheme: GxThemeMode.classic,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ringBox = find.byKey(const ValueKey('gx-focus-ring'));

    // Nothing is drawn before the keyboard moves focus: a mouse user does not
    // get a ring around whatever they last clicked.
    expect(ringBox, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(ringBox, findsOneWidget, reason: 'no ring was drawn for the '
        'focused control');
    final deco = tester.widget<DecoratedBox>(ringBox).decoration
        as BoxDecoration;
    final border = deco.border! as Border;
    final palette = paletteFor(GxThemeMode.classic);
    expect(border.top.color, palette.focusRing);

    // And it is around the focused control, not somewhere else on the page.
    final focused = FocusManager.instance.primaryFocus!.context!
        .findRenderObject()! as RenderBox;
    final want = focused.localToGlobal(Offset.zero) & focused.size;
    final ring = tester.getRect(ringBox);
    expect((ring.center - want.center).distance, lessThan(6),
        reason: 'the ring is at ${ring.center}, the focus is at ${want.center}');
  });

  testWidgets('a tap does not draw the ring, the keyboard does', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTheme: GxThemeMode.classic,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final ringBox = find.byKey(const ValueKey('gx-focus-ring'));

    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    expect(ringBox, findsNothing,
        reason: 'a ring was drawn for a control the pointer just tapped');

    // The same page, then the keyboard: now there has to be one, because the
    // keyboard is how the focus moved.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(ringBox, findsOneWidget,
        reason: 'the keyboard moved focus and no ring was drawn');
  });
}
