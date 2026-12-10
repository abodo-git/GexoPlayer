// The page's subscriptions to the engine end with the page.
//
// player_page subscribed to engine.position and engine.duration and never
// cancelled either. A tick that landed after the page was gone wrote a disposed
// ValueNotifier: an assertion in debug, silence in release, and a person
// reporting "it sometimes crashes when I close it". The engine's own
// subscriptions and the session-focus singleton's are a different case - they
// live as long as the app - and the comment at each says so.
//
// What this proves: a tick after dispose does not throw. It is the pair that
// does the work - the cancel ends the subscription, the mounted check covers a
// tick already in flight - and removing both makes this fail with a write to a
// disposed ValueNotifier, which is the defect. Removing either one alone leaves
// it green, so the test proves the pair and not each half. A listener count
// cannot stand in for the cancel here: the engine holds its own listener on the
// same backend streams for the app's life.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('a position and a duration tick after dispose do not throw',
      (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: backend,
          persist: false,
          initialTracks: [GxTrack('/music/a.mp3', 'A')],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // The page goes away while the backend is still talking.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();

    backend.emitPosition(const Duration(seconds: 42));
    backend.emitDuration(const Duration(minutes: 3));
    await tester.pump();

    expect(tester.takeException(), isNull,
        reason: 'a tick after dispose must reach nobody, not a dead notifier');
  });
}
