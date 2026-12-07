// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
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

  /// Reading order: down the page, and across each row. Rows are told apart by
  /// a vertical gap bigger than a line.
  bool inReadingOrder(List<Rect> rects) {
    for (var i = 1; i < rects.length; i++) {
      final a = rects[i - 1];
      final b = rects[i];
      final sameRow = (a.top - b.top).abs() < 8;
      if (sameRow) {
        if (b.left < a.left - 1) return false;
      } else if (b.top < a.top - 1) {
        return false;
      }
    }
    return true;
  }

  test('the order check rejects a swap', () {
    // The control: two rects out of reading order have to fail the same check
    // the traversal below relies on.
    expect(
      inReadingOrder([
        const Rect.fromLTWH(10, 10, 20, 20),
        const Rect.fromLTWH(60, 10, 20, 20),
      ]),
      isTrue,
    );
    expect(
      inReadingOrder([
        const Rect.fromLTWH(60, 10, 20, 20),
        const Rect.fromLTWH(10, 10, 20, 20),
      ]),
      isFalse,
    );
    expect(
      inReadingOrder([
        const Rect.fromLTWH(10, 80, 20, 20),
        const Rect.fromLTWH(10, 10, 20, 20),
      ]),
      isFalse,
    );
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
    for (var i = 0; i < stops; i++) {
      await step(LogicalKeyboardKey.tab);
      forward.add(focusedRect());
    }
    expect(forward.toSet(), hasLength(stops),
        reason: 'the keyboard is stuck or skipping: $forward');
    expect(inReadingOrder(forward), isTrue,
        reason: 'Tab does not follow the reading order: $forward');
    for (final r in forward) {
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
