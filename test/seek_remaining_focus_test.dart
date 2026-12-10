import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/seek_slider.dart';

import 'support.dart';

/// The remaining-time label is a control, so the keyboard has to reach it.
///
/// It toggles between the elapsed total and the time left, which is a real
/// choice a person makes; it was a GestureDetector with a Focus node and no
/// place in the declared order, so the tab walk never landed on it. On this
/// page the order is a list of numbers (FocusSlots) read by
/// OrderedTraversalPolicy, and a focusable descendant without a number is not
/// merely unordered - the policy has nothing to sort it by.
void main() {
  setUpAll(loadTestFonts);

  testWidgets('the toggle declares its place in the keyboard order',
      (tester) async {
    // The direct assertion of what the fix adds: an order number above the
    // control. Reaching it with Tab alone does not prove this - the walk finds
    // it either way on a small tree - so the number is what is asked for.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GxSeekSlider(
          position: const Duration(seconds: 30),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
          onToggleRemaining: () {},
          label: (text, dim) => Text(text),
        ),
      ),
    ));
    // The tree here holds one control, so the orders in it are the ones this
    // slider declares.
    final orders = tester
        .widgetList<FocusTraversalOrder>(find.byType(FocusTraversalOrder))
        .map((w) => w.order)
        .whereType<NumericFocusOrder>()
        .map((o) => o.order)
        .toList();
    expect(orders, contains(FocusSlots.playerControlRemaining.toDouble()),
        reason: 'the toggle has no declared slot, so it is outside the order '
            'the rest of the page is sorted by: $orders');
  });

  testWidgets('Tab reaches the remaining-time toggle and Enter flips it',
      (tester) async {
    var toggles = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            children: [
              GxFocusSlot(
                slot: FocusSlots.playerControlSeek,
                child: GxSeekSlider(
                  key: const ValueKey('seek'),
                  position: const Duration(seconds: 30),
                  duration: const Duration(minutes: 3),
                  onSeek: (_) {},
                  onToggleRemaining: () => toggles++,
                  label: (text, dim) => Text(text),
                ),
              ),
            ],
          ),
        ),
      ),
    ));

    // Where the keyboard is, read from the focused node's own box: it has to
    // sit inside the toggle's rect. Tab is pressed until it arrives rather than
    // a fixed number of times, because how many stops come first is the layout's
    // business and not this test's.
    final toggleRect = tester.getRect(find.byKey(const ValueKey('remaining-toggle')));
    bool onToggle() {
      final node = FocusManager.instance.primaryFocus;
      final box = node?.context?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || box.size.isEmpty) return false;
      return toggleRect.contains(box.localToGlobal(box.size.center(Offset.zero)));
    }

    var tabs = 0;
    while (!onToggle() && tabs < 4) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 50));
      tabs++;
    }
    expect(onToggle(), isTrue,
        reason: 'four Tabs did not reach the remaining-time toggle');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(toggles, 1, reason: 'Enter on the toggle must flip it');
  });
}
