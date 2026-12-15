import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  late FakeBackend fake;
  late AudioEngine engine;
  final tick = ValueNotifier(0);
  final pos = ValueNotifier(Duration.zero);
  final dur = ValueNotifier(const Duration(minutes: 3, seconds: 41));
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    fake = FakeBackend();
    engine = AudioEngine(
      backend: fake,
      onChanged: () => tick.value++,
      checkFiles: false,
    );
    engine.playlist.add(demoTracks(cover: cover));
    pos.value = Duration.zero;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: tick,
          position: pos,
          duration: dur,
          palette: modernPalette,
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the next line names the next track and sits under the artist', (
    tester,
  ) async {
    await pump(tester);
    final line = find.byKey(const ValueKey('np-next-line'));
    expect(line, findsOneWidget);
    expect(
      find.descendant(of: line, matching: find.textContaining('Amber')),
      findsOneWidget,
    );
    // Hierarchy: the artist name keeps its place above the next line.
    final artist = tester.getRect(find.textContaining('Gexo Quartet').first);
    final rect = tester.getRect(line);
    expect(rect.top, greaterThanOrEqualTo(artist.bottom));
    // ...and the next line stays quieter than the artist name.
    final artistSize = tester
        .widget<Text>(find.textContaining('Gexo Quartet').first)
        .style!
        .fontSize!;
    expect(artistSize, greaterThan(11));
  });

  testWidgets('the sheet lists what is coming and where you are', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('np-next-line')));
    await tester.pumpAndSettle();

    expect(find.text('Playing 1 of 4'), findsOneWidget);
    // Order, not just presence: Amber, then Night Drive, then untagged.
    final rows = ['Amber', 'Night Drive', 'untagged'];
    var last = double.negativeInfinity;
    for (final r in rows) {
      final f = find.descendant(
        of: find.byType(ListTile),
        matching: find.text(r),
      );
      expect(f, findsOneWidget);
      final y = tester.getRect(f).top;
      expect(y, greaterThan(last));
      last = y;
    }
    // The track you are on is not in its own up-next list.
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Blue Hour'),
      ),
      findsNothing,
    );
    // Row numbers are the queue positions, so 2 follows 1.
    expect(find.text('2.'), findsOneWidget);
    expect(find.text('4.'), findsOneWidget);
  });

  testWidgets('tapping a row jumps to that track and closes the sheet', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-2')));
    await tester.pumpAndSettle();
    expect(fake.opened, '/demo/night_drive.mp3');
    expect(find.byKey(const ValueKey('np-up-next-count')), findsNothing);
  });

  testWidgets('the header follows the playing track', (tester) async {
    await pump(tester);
    await tester.runAsync(() => engine.playIndex(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    expect(find.text('Playing 2 of 4'), findsOneWidget);
    // Only what is still ahead.
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Blue Hour'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(ListTile), matching: find.text('Amber')),
      findsNothing,
    );
  });

  testWidgets('on the last track: no next line, and the sheet offers repeat', (
    tester,
  ) async {
    await pump(tester);
    await tester.runAsync(() => engine.playIndex(3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-next-line')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    expect(find.text('Playing 4 of 4'), findsOneWidget);
    expect(find.text('Nothing queued after this track'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('np-repeat-all')));
    await tester.pumpAndSettle();
    expect(engine.playlist.repeat, GxRepeat.all);
    expect(find.byKey(const ValueKey('np-repeat-all')), findsNothing);
  });

  testWidgets('Arabic: header, direction and the number gutter side', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();

    expect(find.text('المقطع 1 من 4'), findsOneWidget);
    final sheetDir = tester.widget<Directionality>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('np-up-next-count')),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(sheetDir.textDirection, TextDirection.rtl);
    // In RTL the row number sits on the right, against the text.
    final numRect = tester.getRect(find.text('2.'));
    final titleRect = tester.getRect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Night Drive'),
      ),
    );
    expect(numRect.center.dx, greaterThan(titleRect.center.dx));
    // The icon leads on the right in Arabic, not on the left.
    final iconRect = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('np-next-line')),
        matching: find.byIcon(Icons.queue_music),
      ),
    );
    final nextText = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('np-next-line')),
        // The line names the artist and the title together when the row holds
        // both, so the name is matched by what it contains.
        matching: find.textContaining('Amber'),
      ),
    );
    expect(iconRect.center.dx, greaterThan(nextText.center.dx));
    // Digits themselves stay left to right.
    expect(
      tester.widget<Text>(find.text('2.')).textDirection,
      TextDirection.ltr,
    );
  });
}
