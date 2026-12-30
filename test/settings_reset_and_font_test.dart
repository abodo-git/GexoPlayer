import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The two settings whose only proof so far was that they were saved: the
/// list's font size, and the reset that puts everything back.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();
  }

  testWidgets('the list font size reaches the list and not the sheet', (
    tester,
  ) async {
    await pump(tester);
    final row = find.byType(ListTile).first;
    double scaleAt(WidgetTester t, Finder f) =>
        MediaQuery.textScalerOf(t.element(f)).scale(10);

    final before = scaleAt(tester, row);
    await openSettings(tester);
    final sheet = find.byKey(const ValueKey('list-font-1.15'));
    await tester.ensureVisible(sheet);
    await tester.pumpAndSettle();
    await tester.tap(sheet);
    await tester.pumpAndSettle();
    expect(scaleAt(tester, find.byKey(const ValueKey('list-font-1.15'))),
        closeTo(before, 0.01),
        reason: 'the sheet that sets the size grew with it: the size belongs to '
            'the list');

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(scaleAt(tester, find.byType(ListTile).first),
        closeTo(before * 1.15, 0.05),
        reason: 'the list did not take the size that was chosen');
  });

  testWidgets('reset asks first, then puts every setting back', (tester) async {
    await pump(tester);
    await openSettings(tester);

    // Change two settings, so the reset has something to undo.
    final step = find.byKey(const ValueKey('skip-10'));
    await tester.ensureVisible(step);
    await tester.pumpAndSettle();
    await tester.tap(step);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(step).selected, isTrue);

    final reset = find.byKey(const ValueKey('reset-settings'));
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();

    // The question, and nothing done until it is answered.
    final confirm = find.byKey(const ValueKey('reset-settings-confirm'));
    expect(confirm, findsOneWidget,
        reason: 'reset ran without asking, or asked without a way to say yes');
    expect(tester.widget<ChoiceChip>(step).selected, isTrue,
        reason: 'the settings changed before the question was answered');

    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('skip-0'))).selected,
        isTrue,
        reason: 'reset left the skip duration where it was');
  });
}
