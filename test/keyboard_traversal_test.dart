// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// Tab has to walk the controls in the order the eye reads them, reach all of
/// them, and come back on Shift-Tab.
///
/// An unreachable control is invisible to whoever cannot use a mouse, and an
/// order that jumps around the screen makes the keyboard a guessing game. The
/// order is asserted as a list of positions, so a change in it fails loudly
/// instead of silently reordering somebody's keyboard.
void main() {
  setUpAll(loadTestFonts);

  /// Reading order, read from the numbers the code declares rather than from
  /// where the boxes landed.
  ///
  /// The geometry this test used to compare - each stop below the last, or to
  /// its right - is only true of one column, and this page is two at 1100 wide.
  /// It held while the queue's rows were Tab stops because the walk never
  /// reached the left pane's lower half; the moment the queue became one stop it
  /// read "down the left column, then over to the right one" as a jump
  /// backwards. The order is a list of numbers in FocusSlots now, so that is
  /// what is asserted, and the boxes only say which stop the keyboard is on.
  bool inSlotOrder(List<int> slots) {
    for (var i = 1; i < slots.length; i++) {
      if (slots[i] < slots[i - 1]) return false;
    }
    return true;
  }

  test('the order check rejects a swap', () {
    // The control: numbers out of order have to fail the same check the walk
    // below relies on.
    expect(inSlotOrder([100, 110, 200, 300]), isTrue);
    expect(inSlotOrder([100, 200, 110]), isFalse);
    expect(inSlotOrder([300, 100]), isFalse);
  });

  testWidgets('Tab walks the controls in reading order and Shift-Tab returns', (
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
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Where each numbered stop is drawn, by its slot. Only used to tell which
    // stop the keyboard is on; the order comes from the numbers.
    Finder byIcon(IconData icon) => find.byWidgetPredicate(
          (w) => w is GxIconButton && w.icon is Icon && (w.icon as Icon).icon == icon,
          description: 'the button drawn with $icon',
        );
    final numbered = <Rect, int>{
      tester.getRect(find.byKey(const ValueKey('mini-toggle'))):
          FocusSlots.topBarMiniToggle,
      tester.getRect(byIcon(Icons.tune)): FocusSlots.topBarEqualizer,
      tester.getRect(find.byKey(const ValueKey('playlist-menu-button'))):
          FocusSlots.topBarPlaylists,
      tester.getRect(find.byKey(const ValueKey('more-menu-button'))):
          FocusSlots.topBarMore,
      tester.getRect(find.byKey(const ValueKey('playlist-chip'))):
          FocusSlots.queueChip,
      tester.getRect(find.byKey(const ValueKey('queue-select'))):
          FocusSlots.queueSelect,
      tester.getRect(find.byKey(const ValueKey('queue-body'))):
          FocusSlots.queueList,
      tester.getRect(byIcon(Icons.skip_previous)):
          FocusSlots.transportPrevious,
      tester.getRect(byIcon(Icons.volume_up)): FocusSlots.transportMute,
    };

    Rect focusedRect() {
      final ro = FocusManager.instance.primaryFocus!.context!
          .findRenderObject()! as RenderBox;
      return ro.localToGlobal(Offset.zero) & ro.size;
    }

    Future<void> step(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));
    }

    // Twelve stops from the top: the whole top bar, the seek row and beyond.
    // The page has more than that (the library list is focusable too), so this
    // walks a fixed window rather than every stop, and says so.
    const stops = 12;
    final forward = <Rect>[];
    final seen = <int>[];
    for (var i = 0; i < stops; i++) {
      await step(LogicalKeyboardKey.tab);
      final rect = focusedRect();
      forward.add(rect);
      final slot = numbered.entries
          .where((e) => e.key.inflate(2).contains(rect.center))
          .map((e) => e.value)
          .firstOrNull;
      if (slot != null && !seen.contains(slot)) seen.add(slot);
    }
    expect(forward.toSet(), hasLength(stops),
        reason: 'the keyboard is stuck or skipping: $forward');
    expect(seen.length, greaterThan(4),
        reason: 'the walk met too few numbered stops to say anything about the '
            'order: $seen');
    expect(inSlotOrder(seen), isTrue,
        reason: 'Tab does not follow the declared order: visited $seen');
    // The queue's stop is a list, and a list is allowed to be big. What this
    // check is for is a focus node the size of the window, which is a stop with
    // nothing to act on.
    final queueRect = tester.getRect(find.byKey(const ValueKey('queue-body')));
    for (final r in forward) {
      if (r == queueRect) continue;
      expect(r.width * r.height, lessThan(1100 * 760 * 0.4),
          reason: 'the page-wide focus node is a Tab stop: $r');
    }

    // Shift-Tab retraces the same path backwards, step for step.
    final back = <Rect>[];
    for (var i = 0; i < stops - 1; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));
      back.add(focusedRect());
    }
    expect(
      back,
      forward.sublist(0, stops - 1).reversed.toList(),
      reason: 'Shift-Tab is not the mirror of Tab',
    );
  });

  testWidgets('Tab wraps from the last stop back to the first', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Rect focusedRect() {
      final ro = FocusManager.instance.primaryFocus!.context!
          .findRenderObject()! as RenderBox;
      return ro.localToGlobal(Offset.zero) & ro.size;
    }

    Future<void> step() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));
    }

    await step();
    final first = focusedRect();
    final seen = <Rect>[first];
    var wrapped = false;
    for (var i = 0; i < 60; i++) {
      await step();
      final r = focusedRect();
      if (r == first) {
        wrapped = true;
        break;
      }
      expect(
        seen,
        isNot(contains(r)),
        reason: 'Tab reached $r twice before it wrapped, so the same control is '
            'in the order more than once',
      );
      seen.add(r);
    }
    expect(wrapped, isTrue, reason: 'Tab stopped dead on the last stop');
    expect(
      seen.length,
      greaterThan(8),
      reason: 'only ${seen.length} stops, so the walk never reached the bottom',
    );
  });
}
