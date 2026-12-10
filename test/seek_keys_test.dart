import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/seek_slider.dart';

import 'support.dart';

/// The seek control without a finger: a keyboard, and a screen reader.
///
/// A mouse drag keeps working when either path is broken, which is why both are
/// pinned here rather than left to the Material slider's reputation. Every test
/// starts on a fresh tree ([pumpFresh]) because focus survives between tests in
/// one file and made two earlier probes report the opposite of the truth.
void main() {
  setUpAll(loadTestFonts);

  Widget harness(ValueChanged<Duration> onSeek) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 360,
          child: GxSeekSlider(
            position: const Duration(seconds: 60),
            duration: const Duration(minutes: 4),
            onSeek: onSeek,
            label: (t, p) => Text(t),
          ),
        ),
      ),
    ),
  );

  testWidgets('a focused slider seeks on an arrow key, once per press', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await pumpFresh(tester, harness(seeks.add));
    // Tab, not a tap: a tap is a seek of its own, and the keyboard path is the
    // one under test.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(seeks, isEmpty, reason: 'tabbing to the control is not a seek');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(seeks.length, 1, reason: 'one press, one seek');
    expect(
      seeks.single,
      greaterThan(const Duration(seconds: 60)),
      reason: 'right moves the playhead forward from where it is',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(seeks.length, 2);
    expect(seeks.last, lessThan(seeks.first), reason: 'left moves it back');
  });

  testWidgets('a screen reader is told the position and can move it', (
    tester,
  ) async {
    final seeks = <Duration>[];
    final handle = tester.ensureSemantics();
    await pumpFresh(tester, harness(seeks.add));
    await tester.pump();

    final node = semanticsSaying(
      tester,
      (d) => d.value.startsWith('Position'),
      what: 'the slider announcing its position',
    );
    final data = node.getSemanticsData();
    expect(
      data.value,
      'Position 1:00',
      reason: 'the announcement is the position, formatted the way the rest of '
          'the app formats time',
    );
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);

    // The action a screen reader sends when the user swipes up on the slider.
    // It reaches onSeek: measured, an increase from 1:00 sought 1:12.
    semanticsOwnerOf(tester).performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(seeks.length, 1, reason: 'the screen reader can move the playhead');
    expect(
      seeks.single,
      greaterThan(const Duration(seconds: 60)),
      reason: 'increase moves forward, the same way Arrow Right does',
    );
    handle.dispose();
  });
}
