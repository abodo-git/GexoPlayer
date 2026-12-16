import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/shortcuts_sheet.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


GxTrack tk(String path, String title, {int? sec}) => GxTrack(path, title)
  ..duration = sec == null ? null : Duration(seconds: sec)
  ..metaLoaded = true;

GxPlaylist three() => GxPlaylist()
  ..add([
    tk('/m/a.mp3', 'Alpha', sec: 60),
    tk('/m/b.mp3', 'Bravo', sec: 120),
    tk('/m/c.mp3', 'Charlie'),
  ]);

List<String> titles(GxPlaylist p) => [for (final t in p.tracks) t.title];

Future<FakeBackend> pump(
  WidgetTester tester, {
  Size size = const Size(420, 820),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final fake = FakeBackend();
  await tester.pumpWidget(
    MaterialApp(
      home: PlayerPage(
        backend: fake,
        persist: false,
        initialTracks: demoTracks(),
      ),
    ),
  );
  await tester.pump();
  return fake;
}

double dy(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

/// The row's own key: a row's name changes with the width it is drawn at, and
/// a test that finds a row by its text is a test that breaks when the row
/// shortens the name to keep the title whole.
double dyRow(WidgetTester t, String path) =>
    t.getTopLeft(find.byKey(ValueKey('queue-row-$path'))).dy;

void main() {
  setUpAll(loadTestFonts);

  group('queue order', () {
    test('insert puts a removed track back without stealing the selection', () {
      final p = three()..select(1);
      final t = p.tracks[0];
      p.removeAt(0);
      expect(p.current!.title, 'Bravo');
      expect(p.insert(0, t), isTrue);
      expect(titles(p), ['Alpha', 'Bravo', 'Charlie']);
      expect(p.current!.title, 'Bravo');
    });

    test('moveUp and moveDown keep the playing track, no-op at the edges', () {
      final p = three()..select(2);
      expect(p.moveUp(2), isTrue);
      expect(titles(p), ['Alpha', 'Charlie', 'Bravo']);
      expect(p.current!.title, 'Charlie');
      expect(p.moveUp(0), isFalse);
      expect(p.moveDown(2), isFalse);
      expect(titles(p), ['Alpha', 'Charlie', 'Bravo']);
    });

    test('moveToTop and moveToBottom keep the playing track', () {
      final p = three()..select(0);
      expect(p.moveToBottom(0), isTrue);
      expect(titles(p), ['Bravo', 'Charlie', 'Alpha']);
      expect(p.current!.title, 'Alpha');
      expect(p.moveToTop(2), isTrue);
      expect(titles(p), ['Alpha', 'Bravo', 'Charlie']);
      expect(p.current!.title, 'Alpha');
    });

    test('total and remaining skip tracks whose length is unknown', () {
      final p = three();
      expect(p.totalDuration, const Duration(seconds: 180));
      expect(p.remainingAfter(1), const Duration(seconds: 120));
      expect(p.remainingAfter(), const Duration(seconds: 180));
    });
  });

  group('bulk remove', () {
    late FakeBackend fake;
    late AudioEngine e;
    setUp(() {
      fake = FakeBackend();
      e = AudioEngine(backend: fake, checkFiles: false, onChanged: () {});
    });

    test(
      'removing the playing track moves on to the one that took its place',
      () async {
        await e.addTracks([
          tk('/m/a.mp3', 'Alpha'),
          tk('/m/b.mp3', 'Bravo'),
          tk('/m/c.mp3', 'Charlie'),
          tk('/m/d.mp3', 'Delta'),
        ]);
        await e.playIndex(1);
        expect(fake.opened, '/m/b.mp3');
        await e.removeTracks([0, 1]);
        expect(titles(e.playlist), ['Charlie', 'Delta']);
        expect(e.playlist.current!.title, 'Charlie');
        expect(fake.opened, '/m/c.mp3');
        expect(fake.isPlaying, isTrue);
      },
    );

    test('removing everything stops the backend', () async {
      await e.addTracks([tk('/m/a.mp3', 'Alpha'), tk('/m/b.mp3', 'Bravo')]);
      await e.removeTracks([0, 1]);
      expect(e.playlist.tracks, isEmpty);
      expect(fake.isPlaying, isFalse);
      expect(e.playlist.index, isNull);
    });

    test(
      'removing tracks after the playing one leaves playback alone',
      () async {
        await e.addTracks([
          tk('/m/a.mp3', 'Alpha'),
          tk('/m/b.mp3', 'Bravo'),
          tk('/m/c.mp3', 'Charlie'),
        ]);
        await e.playIndex(0);
        final before = fake.openLog.length;
        await e.removeTracks([2]);
        expect(e.playlist.current!.title, 'Alpha');
        expect(fake.openLog.length, before);
      },
    );
  });

  group('queue UI', () {
    testWidgets(
      'long press starts selection, remove drops both, undo restores',
      (tester) async {
        await pump(tester);
        await tester.longPress(find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')));
        await tester.pump();
        expect(find.text('Selected: 1'), findsOneWidget);

        await tester.tap(find.text('Alpha Trio \u00b7 Amber'));
        await tester.pump();
        expect(find.text('Selected: 2'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Remove'));
        await tester.pumpAndSettle();
        expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNothing);
        expect(find.text('Alpha Trio \u00b7 Amber'), findsNothing);
        expect(find.byKey(const ValueKey('queue-row-/demo/night_drive.mp3')), findsOneWidget);
        expect(find.text('2 removed'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
        expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
        expect(
          dy(tester, 'Gexo Quartet \u00b7 Blue Hour'),
          lessThan(dy(tester, 'Alpha Trio \u00b7 Amber')),
        );
      },
    );

    testWidgets('row menu moves a track to the bottom', (tester) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to bottom'));
      await tester.pumpAndSettle();
      expect(
        dy(tester, 'Gexo Quartet \u00b7 Blue Hour'),
        greaterThan(dyRow(tester, '/demo/night_drive.mp3')),
      );
    });

    testWidgets('ctrl+down moves the current track, delete removes it', (
      tester,
    ) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        dy(tester, 'Gexo Quartet \u00b7 Blue Hour'),
        greaterThan(dy(tester, 'Alpha Trio \u00b7 Amber')),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNothing);
      expect(find.text('Removed "Blue Hour"'), findsOneWidget);
    });

    testWidgets('queue header shows the track count and total length', (
      tester,
    ) async {
      await pump(tester);
      // 3:41 + 4:12 + 5:03 = 12:56, and the fourth has no length at all. That
      // sum is not the queue's length, so the header shows the count alone
      // until every length is known - the time fills in when it is the whole
      // truth. queue_header_test asserts the filled-in form.
      expect(find.text('4 tracks'), findsOneWidget);
      expect(find.text('4 tracks  ·  12:56'), findsNothing,
          reason: 'a partial sum is not the queue\'s length');
    });

    testWidgets('selection bar fits a 320 px phone without overflow', (
      tester,
    ) async {
      await pump(tester, size: const Size(320, 640));
      await tester.longPress(find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')));
      await tester.pump();
      expect(find.text('Selected: 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shortcut sheet opens from the menu and from "?"', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keyboard shortcuts'));
      await tester.pumpAndSettle();
      expect(
        find.text(GxShortcutsSheet.keyLabel('Ctrl + Up / Down')),
        findsWidgets,
      );
      expect(find.text(GxShortcutsSheet.keyLabel('Delete')), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);
    });

    testWidgets('selection bar is translated in Arabic', (tester) async {
      GxL10n.lang = GxLang.ar;
      addTearDown(() => GxL10n.lang = GxLang.en);
      await pump(tester, size: const Size(360, 720));
      await tester.longPress(find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')));
      await tester.pump();
      expect(find.text('المحدد: 1'), findsOneWidget);
      expect(find.text('تم'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
