import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

import 'package:path/path.dart' as p;

Future<FakeBackend> pump(
  WidgetTester tester, {
  GxThemeMode theme = GxThemeMode.modern,
  Size size = const Size(420, 820),
  GlobalKey? key,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final fake = FakeBackend();
  final cover = File('test/fixtures/cover.png').readAsBytesSync();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: PlayerPage(
          backend: fake,
          persist: false,
          initialTheme: theme,
          initialTracks: demoTracks(cover: cover),
        ),
      ),
    ),
  );
  await tester.pump();
  return fake;
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('shows tracks with artist and length, current track in LCD', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
    expect(find.text('3:41'), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsOneWidget);
    expect(find.text('untagged'), findsOneWidget);
    expect(find.text('Blue Hour'), findsOneWidget); // LCD title
  });

  testWidgets('tapping a row plays it; keyboard space pauses', (tester) async {
    final fake = await pump(tester);
    await tester.tap(find.text('Alpha Trio \u00b7 Amber'));
    await tester.pump();
    expect(fake.opened, '/demo/amber.flac');
    expect(fake.isPlaying, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(fake.isPlaying, isFalse);
  });

  testWidgets('search filters the playlist and shows no-match state', (
    tester,
  ) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'neon');
    await tester.pump();
    expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsOneWidget);
    expect(find.text('Alpha Trio \u00b7 Amber'), findsNothing);
    expect(find.text('1 found'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('Nothing matches that'), findsOneWidget);
    expect(find.text('Try a shorter word.'), findsOneWidget);
  });

  testWidgets('typing in search does not trigger shortcuts', (tester) async {
    final fake = await pump(tester);
    await tester.tap(find.byTooltip(tr('Search (Ctrl+F)')));
    await tester.pump();
    await tester.pump();
    final before = fake.isPlaying;
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(fake.isPlaying, before);
  });

  testWidgets('speed menu applies to the backend', (tester) async {
    final fake = await pump(tester);
    await tester.tap(find.byTooltip(tr('Playback speed')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5x').last);
    await tester.pumpAndSettle();
    expect(fake.speed, 1.5);
  });

  testWidgets('play next marks the row with a queue badge', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip(tr('Track actions')).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(find.text('Q1'), findsOneWidget);
  });

  testWidgets('mute button silences the backend', (tester) async {
    final fake = await pump(tester);
    await tester.tap(find.byTooltip(tr('Mute (M)')));
    await tester.pump();
    expect(fake.volume, 0);
  });

  testWidgets('shuffle and repeat say which state they are in', (tester) async {
    // Colour is not a label. The screen reader reads the tooltip, and it said
    // "Shuffle (S)" whether the queue was being shuffled or not, and
    // "Repeat (R)" for three different modes.
    await pump(tester);
    expect(find.byTooltip(tr('Shuffle off (S)')), findsOneWidget);
    expect(find.byTooltip(tr('Repeat off (R)')), findsOneWidget);
    await tester.tap(find.byTooltip(tr('Shuffle off (S)')));
    await tester.pump();
    expect(find.byTooltip(tr('Shuffle on (S)')), findsOneWidget);

    await tester.tap(find.byTooltip(tr('Repeat off (R)')));
    await tester.pump();
    expect(find.byTooltip(tr('Repeat all (R)')), findsOneWidget);
    await tester.tap(find.byTooltip(tr('Repeat all (R)')));
    await tester.pump();
    expect(find.byTooltip(tr('Repeat one (R)')), findsOneWidget);
    await tester.tap(find.byTooltip(tr('Repeat one (R)')));
    await tester.pump();
    expect(find.byTooltip(tr('Repeat off (R)')), findsOneWidget,
        reason: 'the cycle comes back to off');
  });

  testWidgets('a muted player offers to unmute, not to mute', (tester) async {
    // The tooltip is the button's own account of what it will do. Saying
    // "Mute" while a press would unmute is a small lie, and the screen reader
    // says the same words.
    await pump(tester);
    expect(find.byTooltip(tr('Unmute (M)')), findsNothing);
    await tester.tap(find.byTooltip(tr('Mute (M)')));
    await tester.pump();
    expect(find.byTooltip(tr('Unmute (M)')), findsOneWidget,
        reason: 'the button says what a press would do now');
    expect(find.byTooltip(tr('Mute (M)')), findsNothing);
    await tester.tap(find.byTooltip(tr('Unmute (M)')));
    await tester.pump();
    expect(find.byTooltip(tr('Mute (M)')), findsOneWidget);
  });

  final dir = Platform.environment['SHOTS_DIR'];
  for (final t in GxThemeMode.values) {
    testWidgets('screenshot phone ${t.name}', (tester) async {
      final key = GlobalKey();
      await pump(tester, theme: t, key: key);
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await savePng(tester, key, p.join(dir!, 'phone_${t.name}.png'));
    }, skip: dir == null);
    testWidgets('screenshot desktop ${t.name}', (tester) async {
      final key = GlobalKey();
      await pump(tester, theme: t, key: key, size: const Size(1280, 720));
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await savePng(tester, key, p.join(dir!, 'desktop_${t.name}.png'));
    }, skip: dir == null);
  }
}
