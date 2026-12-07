import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/level_meter.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  test('dB to level mapping', () {
    expect(gxDbToLevel('0'), 1.0);
    expect(gxDbToLevel('-30.0'), closeTo(0.5, 1e-9));
    expect(gxDbToLevel('-60'), 0.0);
    expect(gxDbToLevel('-90'), 0.0);
    expect(gxDbToLevel('-inf'), 0.0);
    expect(gxDbToLevel('3.2'), 1.0);
    expect(gxDbToLevel(''), isNull);
    expect(gxDbToLevel('abc'), isNull);
    expect(gxDbToLevel(null), isNull);
  });

  test('meter flag persists, default off', () {
    expect(GxPlayerState().meter, false);
    final s = GxPlayerState()..meter = true;
    expect(GxPlayerState.fromJson(s.toJson()).meter, true);
  });

  testWidgets('meter is hidden by default; switch turns on the probe', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final fake = FakeBackend()..nextLevel = 0.7;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('level-meter')), findsNothing);
    expect(fake.meterOn, false);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('level-meter-switch')));
    await tester.pumpAndSettle();
    expect(fake.meterOn, true);
    await tester.tapAt(const Offset(10, 10)); // close sheet
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('level-meter')), findsOneWidget);
    await fake.open('/x.mp3'); // playing
    await tester.pump(const Duration(milliseconds: 300));
    final st = tester.state(find.byType(GxLevelMeter)) as dynamic;
    expect(st.hasData, isTrue);
    // Dispose cleanly (timers cancelled).
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a meter the engine refuses stays off and says why', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    // The engine we ship has no astats: it refuses the chain outright.
    final fake = FakeBackend()..meterAvailable = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('level-meter-switch')));
    await tester.pumpAndSettle();

    expect(fake.meterOn, false, reason: 'the engine refused, so nothing is on');
    final sw = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('level-meter-switch')),
    );
    expect(sw.value, false, reason: 'the switch must not read as on');
    expect(
      find.text('This audio engine cannot measure levels'),
      findsOneWidget,
      reason: 'a refusal the user cannot see is a silent failure',
    );
    // Playback is untouched by the refusal.
    await fake.open('/x.mp3');
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.isPlaying, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
