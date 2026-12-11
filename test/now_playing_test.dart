import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

const lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n[00:20.00]Blue hour, blue hour\n[00:25.00]Stay a little longer\n';

void main() {
  setUpAll(loadTestFonts);

  late FakeBackend fake;
  late AudioEngine engine;
  final tick = ValueNotifier(0);
  final pos = ValueNotifier(Duration.zero);
  final dur = ValueNotifier(const Duration(minutes: 3, seconds: 41));
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  Future<GlobalKey> pump(WidgetTester tester, {bool withLyrics = true}) async {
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
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: NowPlayingPage(
            engine: engine,
            changes: tick,
            position: pos,
            duration: dur,
            palette: modernPalette,
            lyricsLoader: (_) async => withLyrics ? GxLyrics.parse(lrc) : null,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    return key;
  }

  testWidgets('shows title, artist, lyrics, and highlights the current line', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Blue Hour'), findsOneWidget);
    expect(find.textContaining('Gexo Quartet'), findsOneWidget);
    expect(find.text('Streetlights hum along the shore'), findsOneWidget);
    pos.value = const Duration(seconds: 11);
    await tester.pumpAndSettle();
    final style = tester
        .widget<Text>(find.text('Hold the colour of the evening'))
        .style!;
    expect(style.fontWeight, FontWeight.bold);
    final other = tester
        .widget<Text>(find.text('Waves keep time on the empty pier'))
        .style!;
    expect(other.fontWeight, FontWeight.normal);
  });

  testWidgets('tapping a lyric line seeks to it', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Before it fades from here'));
    await tester.pump();
    expect(fake.lastSeek, const Duration(seconds: 15));
  });

  testWidgets('no lyrics shows a hint', (tester) async {
    await pump(tester, withLyrics: false);
    expect(find.textContaining('No lyrics found'), findsOneWidget);
  });

  testWidgets('play button toggles and next advances', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(fake.isPlaying, isTrue);
    await tester.tap(find.byTooltip('Next'));
    await tester.pump();
    expect(fake.opened, '/demo/amber.flac');
  });

  testWidgets('tapping the player card opens the now-playing screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(cover: cover),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Blue Hour').first);
    await tester.pumpAndSettle();
    expect(find.text('Now playing'), findsOneWidget);
  });

  final dir = Platform.environment['SHOTS_DIR'];
  testWidgets('screenshot now playing with lyrics', (tester) async {
    final key = await pump(tester);
    pos.value = const Duration(seconds: 12);
    await tester.pumpAndSettle();
    await savePng(tester, key, '${dir!}/now_playing.png');
  }, skip: dir == null);

  testWidgets('a lyric line past the end of the track says so instead of seeking',
      (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final f = FakeBackend();
    final e = AudioEngine(
      backend: f,
      onChanged: () => tick.value++,
      checkFiles: false,
    );
    e.playlist.add(demoTracks(cover: cover));
    final p0 = ValueNotifier(Duration.zero);
    // Three minutes, and a last line stamped at four: the shape an .lrc takes
    // when it was written for a longer edit, or when [offset:] moved every line
    // later. The tap must not ask the backend for a position past the audio.
    final d0 = ValueNotifier(const Duration(minutes: 3));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: tick,
          position: p0,
          duration: d0,
          palette: modernPalette,
          lyricsLoader: (_) async =>
              GxLyrics.parse('[00:05.00]early line\n[04:00.00]late line\n'),
        ),
      ),
    ));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('late line'));
    await tester.pumpAndSettle();
    expect(f.seeks, isEmpty,
        reason: 'the tap asked the backend to seek to ${f.seeks} on a '
            'three-minute track; on the real backend that completes the track, '
            'so a tap meant to replay a line ends the song');
    expect(find.text('That lyric line is past the end of the track'),
        findsOneWidget,
        reason: 'a tap that does nothing has to say why');

    await tester.tap(find.text('early line'));
    await tester.pumpAndSettle();
    expect(f.seeks, [const Duration(seconds: 5)],
        reason: 'an in-range line still seeks, so the guard is not a mute');
  });
}
