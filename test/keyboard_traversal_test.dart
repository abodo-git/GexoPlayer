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

    const stops = 10;
    final forward = <Rect>[];
    for (var i = 0; i < stops; i++) {
      await step(LogicalKeyboardKey.tab);
      forward.add(focusedRect());
    }

    expect(forward.toSet(), hasLength(stops),
        reason: 'the keyboard is stuck on one control: $forward');
    expect(inReadingOrder(forward), isTrue,
        reason: 'Tab does not follow the reading order: $forward');

    // Every control in the top bar and the transport is reached.
    expect(forward.where((r) => r.top < 60).length, greaterThanOrEqualTo(6),
        reason: 'the top bar has six controls and Tab reached '
            '${forward.where((r) => r.top < 60).length}');

    // Shift-Tab retraces the same path backwards, so nothing is one-way.
    final back = <Rect>[];
    // Nine steps: the tenth would leave the controls for the page's own focus
    // node, which is not a control a keyboard user is choosing between.
    for (var i = 0; i < stops - 1; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));
      back.add(focusedRect());
    }
    expect(back.length, stops - 1);
    // Backwards, in reading order: the reverse walk is the forward order
    // reversed, and it ends where the forward walk started.
    expect(inReadingOrder(back.reversed.toList()), isTrue,
        reason: 'Shift-Tab does not walk back up the page: $back');
    expect(back.last, forward.first,
        reason: 'Shift-Tab did not come back to the first control');
  });
}
