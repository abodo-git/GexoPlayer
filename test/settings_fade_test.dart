import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('the fade is off until chosen, and choosing it tells the engine', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: fake,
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

    final off = find.byKey(const ValueKey('fade-0'));
    expect(
      tester.widget<ChoiceChip>(off).selected,
      isTrue,
      reason: 'the fade must be off until someone chooses it',
    );
    final before = fake.volumeWrites;

    final four = find.byKey(const ValueKey('fade-4000'));
    await tester.ensureVisible(four);
    await tester.pumpAndSettle();
    await tester.tap(four);
    await tester.pumpAndSettle();

    expect(tester.widget<ChoiceChip>(four).selected, isTrue);
    expect(tester.widget<ChoiceChip>(off).selected, isFalse);
    expect(
      fake.volumeWrites,
      greaterThan(before),
      reason: 'the engine owns the envelope, and it was never told',
    );
  });
}
