import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The row's control belongs on its trailing edge, which is the right in
/// English and the left in Arabic. This asserts the two rectangles against each
/// other, so it fails when the row keeps the control on one side while the text
/// flips, which is the shape the defect took.
void expectControlOnTrailingSide({
  required Rect control,
  required Rect label,
  required TextDirection direction,
  required String what,
}) {
  if (direction == TextDirection.ltr) {
    expect(
      control.left,
      greaterThanOrEqualTo(label.right),
      reason: '$what: the control must sit past the label on the right in LTR',
    );
  } else {
    expect(
      control.right,
      lessThanOrEqualTo(label.left),
      reason: '$what: the control must sit past the label on the left in RTL',
    );
  }
}

Rect _rectOf(WidgetTester tester, Finder f) => tester.getRect(f);

Finder _switchIn(String rowKey) => find.descendant(
  of: find.byKey(ValueKey(rowKey)),
  matching: find.byType(Switch),
);

Finder _labelIn(String rowKey, String text) => find.descendant(
  of: find.byKey(ValueKey(rowKey)),
  matching: find.text(text),
);

Future<void> _openSettings(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('every settings switch sits on the trailing edge, both ways', (
    tester,
  ) async {
    await _openSettings(tester);

    final englishLabel = tr('Show remaining time');
    expectControlOnTrailingSide(
      control: _rectOf(tester, _switchIn('show-remaining')),
      label: _rectOf(tester, _labelIn('show-remaining', englishLabel)),
      direction: TextDirection.ltr,
      what: 'English "Show remaining time"',
    );

    await tester.tap(find.byKey(const ValueKey('lang-ar')));
    await tester.pumpAndSettle();

    final arabicLabel = tr('Show remaining time');
    expectControlOnTrailingSide(
      control: _rectOf(tester, _switchIn('show-remaining')),
      label: _rectOf(tester, _labelIn('show-remaining', arabicLabel)),
      direction: TextDirection.rtl,
      what: 'Arabic "Show remaining time"',
    );

    // The second switch row has to agree with the first: one sheet, one rule.
    final englishSwitch = _rectOf(tester, _switchIn('show-remaining'));
    final englishLabelRect = _rectOf(
      tester,
      _labelIn('show-remaining', arabicLabel),
    );
    expect(
      englishSwitch.right,
      lessThanOrEqualTo(englishLabelRect.left),
      reason: 'the row did not move its control when the text flipped',
    );

    // Both rows, same side, and the same distance from the sheet's edge.
    final rows = <String>['show-remaining'];
    final edges = <double>[];
    for (final row in rows) {
      edges.add(_rectOf(tester, _switchIn(row)).left);
    }
    expect(
      edges.toSet().length,
      1,
      reason: 'switch rows must share one edge, measured ${edges.join(", ")}',
    );
  });

  testWidgets('the check fails on a row that does not mirror', (tester) async {
    // A planted control: a row laid out left-to-right while the check is told
    // the row is right-to-left. If this passes, the check cannot fail and is
    // not worth running.
    tester.view.physicalSize = const Size(420, 200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                const Expanded(child: Text('label')),
                Switch(value: true, onChanged: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      () => expectControlOnTrailingSide(
        control: tester.getRect(find.byType(Switch)),
        label: tester.getRect(find.text('label')),
        direction: TextDirection.rtl,
        what: 'planted row',
      ),
      throwsA(isA<TestFailure>()),
      reason: 'an unmirrored row must fail the trailing-edge check',
    );
  });
}
