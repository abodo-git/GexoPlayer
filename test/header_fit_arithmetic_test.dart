import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

/// The header decides what it can afford by subtracting a width for each
/// control in the row. Those widths were four pixels short for every icon
/// button: the row asked for 40 where the button takes 44, so the arithmetic
/// said the name fit while the layout had to draw it past the edge.
///
/// No 1x case could show it - the shortfall stayed inside the space the name
/// did not use - and the file next door could not either, because it loads the
/// app's Arabic font, which is narrower than the one this test runs on. This
/// sweep runs at 2x text with the default test font, where the name is long
/// enough for the shortfall to reach the edge: at 640 wide the header
/// overflowed by 9 pixels before the widths were corrected.
void main() {
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> openEmpty(WidgetTester tester, double w) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = Size(w, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(backend: FakeBackend(), persist: false),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('2x text never draws the header past its row', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (var w = 320; w <= 800; w += 20) {
      await openEmpty(tester, w.toDouble());
      expect(
        tester.takeException(),
        isNull,
        reason: 'the header stayed inside its row at ${w}px with 2x text',
      );
    }
    // The width that overflowed, named rather than left to the loop index.
    await openEmpty(tester, 640);
    expect(tester.takeException(), isNull,
        reason: '640 with 2x text is the case that overflowed');
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget,
        reason: 'the brand mark stays when the name gives way');
  });
}
