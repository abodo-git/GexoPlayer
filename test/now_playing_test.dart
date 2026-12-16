import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:gexoplayer/core/strings.dart';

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

  testWidgets('the readout says the elapsed time, and --:-- for a length it '
      'does not have', (tester) async {
    await pump(tester);
    addTearDown(() => dur.value = const Duration(minutes: 3, seconds: 41));
    // With a length: the elapsed time and the total.
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('3:41'), findsOneWidget);
    // Without one: the row says it does not know, on both sides. An idle row
    // is not a measurement of zero, and one rule covers the position and the
    // length together.
    dur.value = Duration.zero;
    await tester.pumpAndSettle();
    // Nothing is measured until the length arrives, so both sides say so.
    expect(find.text('--:--'), findsNWidgets(2));
    expect(find.text('0:00'), findsNothing);
  });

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
    await tester.tap(find.byTooltip(tr('Play')));
    await tester.pump();
    expect(fake.isPlaying, isTrue);
    await tester.tap(find.byTooltip(tr('Next')));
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
    await savePng(tester, key, p.join(dir!, 'now_playing.png'));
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

  testWidgets('a track change re-centres the band even at the same line number',
      (tester) async {
    // The band scrolls only when the current line number changes, and the
    // number is remembered across tracks. Two tracks whose current line is the
    // same number is the case that hides the difference: the previous track's
    // offset is clamped by its own short lyric list, and without a reset the new
    // track keeps that offset and never centres.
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
    final p1 = ValueNotifier(const Duration(seconds: 61));
    String lyrics(int n) => [
          for (var i = 0; i < n; i++)
            '[00:${(i * 5).toString().padLeft(2, "0")}.00]line $i',
        ].join('\n');
    // Thirteen lines and forty, both at line 12 when the track changes: the
    // short list cannot scroll as far, so the two targets differ.
    final short = GxLyrics.parse(lyrics(13));
    final long = GxLyrics.parse(lyrics(40));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: tick,
          position: p1,
          duration: dur,
          palette: modernPalette,
          lyricsLoader: (path) async =>
              path == '/demo/blue_hour.mp3' ? short : long,
        ),
      ),
    ));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final vp = scroll.viewportDimension;
    final before = scroll.pixels;
    // ignore: avoid_print
    print('lyrics band: viewport ${vp}px, first track offset $before');

    await tester.tap(find.byTooltip(tr('Next')));
    await tester.pumpAndSettle();

    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    // Where line 12 belongs in a forty-line list, in this band: the line's own
    // middle on the viewport's middle, which is half a line. This case carried a
    // whole line here, matching the page's own off-by-half-a-line, and the floor
    // case in test/lyrics_lines_fit_test.dart is what found it - at 360x480 the
    // sung line came out entirely above the band.
    final want = (12 * 38.0 - vp / 2 + 38.0 / 2).clamp(0.0, 40 * 38.0 - vp);
    expect(want, greaterThan(0.0),
        reason: 'the instrument is wrong, not the product: this band is $vp px '
            'and line 12 cannot be centred in it');
    expect(after, closeTo(want, 1.0),
        reason: 'the new track is at line 12 of forty, which belongs at $want, '
            'and the band is at $after - the offset the thirteen-line track '
            'left behind, so a track change can leave the band where the '
            'previous song put it');
  });

  testWidgets('a lyric line the track never reaches is struck through',
      (tester) async {
    // The tap already refuses the line; this is the same fact said before the
    // tap, in the language the queue uses for a file that is not there: red and
    // struck through. Without it the line looks exactly as playable as the rest.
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
    final d0 = ValueNotifier(const Duration(minutes: 3));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: tick,
          position: ValueNotifier(Duration.zero),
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

    TextStyle styleOf(String text) =>
        tester.widget<Text>(find.text(text)).style!;
    expect(styleOf('late line').decoration, TextDecoration.lineThrough,
        reason: 'the line at 4:00 is past the end of a three-minute track and '
            'looks playable');
    expect(styleOf('late line').color, Colors.redAccent);
    expect(styleOf('early line').decoration, isNot(TextDecoration.lineThrough),
        reason: 'an in-range line must not be marked, or the mark means nothing');

    // A length that arrives late must reach the band: the lyrics can be parsed
    // before the engine knows how long the track is.
    d0.value = const Duration(minutes: 5);
    await tester.pumpAndSettle();
    expect(styleOf('late line').decoration, isNot(TextDecoration.lineThrough),
        reason: 'the track is five minutes long now, so 4:00 is inside it');
  });

  testWidgets('lines that share a stamp are current together', (tester) async {
    // Simultaneous vocals are written as several lines on one stamp. The last of
    // them is not more current than the first: measured before this, the first of
    // a pair came back not bold while the second did, and the band scrolled to
    // the second, which pushed the opening line off the top.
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
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: tick,
          position: ValueNotifier(const Duration(seconds: 6)),
          duration: dur,
          palette: modernPalette,
          lyricsLoader: (_) async => GxLyrics.parse(
              '[00:05.00]first of pair\n[00:05.00]second of pair\n'
              '[00:10.00]later line\n'),
        ),
      ),
    ));
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    bool bold(String t) =>
        tester.widget<Text>(find.text(t)).style!.fontWeight == FontWeight.bold;
    expect(bold('first of pair'), isTrue,
        reason: 'both lines start at 0:05, so both are being sung');
    expect(bold('second of pair'), isTrue);
    expect(bold('later line'), isFalse,
        reason: 'a line that has not started must not look current');
  });

  testWidgets('the up-next line names the artist when it fits', (tester) async {
    await pump(tester);
    // 420 wide holds it: the name has four fifths of the row, not half. The next
    // track has no cover on this screen, so the artist is not named anywhere
    // else and the line is the only place it can be.
    expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
  });

  testWidgets('the up-next line drops the artist before it cuts the title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 640);
    addTearDown(tester.view.resetPhysicalSize);
    await pump(tester);
    tester.view.physicalSize = const Size(280, 640);
    await tester.pumpAndSettle();
    expect(find.text('Alpha Trio \u00b7 Amber'), findsNothing);
    expect(find.text('Amber'), findsWidgets);
  });
}
