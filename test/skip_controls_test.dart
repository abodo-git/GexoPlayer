import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The skip buttons exist only when the skip duration is set, and they jump by
/// the number that was set.
///
/// Off is the default: two buttons that move the playhead by a number nobody
/// chose are two buttons that look like they might do anything. On, they sit
/// either side of play - back before it, forward after it - and the step is the
/// one chosen in settings, not a number of the app's own.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester, FakeBackend fake) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: fake,
        persist: false,
        initialTracks: demoTracks(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder back(int s) => find.byTooltip(
      tr('Skip back {} seconds').replaceFirst('{}', '$s'));
  Finder forward(int s) => find.byTooltip(
      tr('Skip forward {} seconds').replaceFirst('{}', '$s'));

  testWidgets('off by default: no skip buttons at all', (tester) async {
    final fake = FakeBackend();
    await pump(tester, fake);
    expect(find.byIcon(Icons.replay_10), findsNothing);
    expect(find.byIcon(Icons.forward_10), findsNothing);
  });

  testWidgets('a step in settings brings them out, and they move by it', (
    tester,
  ) async {
    final fake = FakeBackend();
    await pump(tester, fake);
    fake.emitPosition(const Duration(seconds: 40));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('skip-10')));
    await tester.pumpAndSettle();
    // The sheet goes away the way a person dismisses it.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(back(10), findsOneWidget,
        reason: 'the skip duration is set and there is no way to skip back');
    expect(forward(10), findsOneWidget,
        reason: 'the skip duration is set and there is no way to skip forward');

    await tester.tap(forward(10));
    await tester.pumpAndSettle();
    expect(fake.seeks, contains(const Duration(seconds: 50)),
        reason: 'forward did not move the playhead by the step that was set');

    await tester.tap(back(10));
    await tester.pumpAndSettle();
    expect(fake.seeks, contains(const Duration(seconds: 30)),
        reason: 'back did not move the playhead by the step that was set');
  });
}
