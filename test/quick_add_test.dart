import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// One way to add music, and never none.
///
/// The header carries the quick add in every mode. It is the first thing the
/// row gives up when the width runs out, and when it goes the three-dot menu
/// carries the same two flows - so a person is never looking at a screen with
/// no way to add, and never at one with two.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester, Size size, {bool frame = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        // The window's own four controls take the row's width on the platform
        // this ships on, and they are the reason there is no room left at 360.
        frame: frame ? FakeFramePort() : null,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a window has the quick add in the header, and it opens both '
      'flows', (tester) async {
    await pump(tester, const Size(1200, 800));
    final button = find.byKey(const ValueKey('quick-add-button'));
    expect(button, findsOneWidget,
        reason: 'the header has no way to add music');
    expect(find.byTooltip(tr('Add music')), findsOneWidget,
        reason: 'the button says nothing to a pointer or a screen reader');

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-add-files')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-add-folder')), findsOneWidget);
  });

  testWidgets('the same button is in the narrow modes, not only the wide one', (
    tester,
  ) async {
    // 600 wide is the medium layout: the button is the app's, not the wide
    // window's.
    await pump(tester, const Size(600, 800));
    expect(find.byKey(const ValueKey('quick-add-button')), findsOneWidget);
  });

  testWidgets('when the row runs out of width the menu carries it instead', (
    tester,
  ) async {
    await pump(tester, const Size(360, 480), frame: true);
    expect(find.byKey(const ValueKey('quick-add-button')), findsNothing,
        reason: 'the header drew a button it had no room for');
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(tr('Add files')), findsOneWidget,
        reason: 'the header gave up the button and nothing else carries the '
            'action: this screen cannot add music at all');
    expect(find.text(tr('Add folder')), findsOneWidget);
  });

  testWidgets('the wide window does not also carry the two menu rows', (
    tester,
  ) async {
    await pump(tester, const Size(1200, 800));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(tr('Add files')), findsNothing,
        reason: 'two ways to add on one screen is the thing he asked me to '
            'avoid');
  });
}
