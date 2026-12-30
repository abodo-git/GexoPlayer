import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/folder_pick.dart';
import 'support/folder_listing.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:flutter/services.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';
import 'package:path/path.dart' as gx_path;

import 'support/log_cleanup.dart';

/// A file that is not there, and what the screen says about it.
///
/// Skipping is right - a missing file must not stop the music - but the screen
/// used to say nothing at all, so a queue that walked past a track looked
/// exactly like one that played straight through. Two places say it now, and
/// they do different jobs: the notice on the now-playing screen is the event
/// of passing the track over, and the strike on the up-next row is the state
/// of that row, which is still in the queue and still looks playable without
/// it.
// In-memory stores: a widget test's clock never runs a file read to completion,
// so a test that waits on one proves nothing about the page.
class _MemoryState extends StateStore {
  _MemoryState(this.state) : super(file: null);
  final GxPlayerState state;
  @override
  Future<GxPlayerState> load() async => state;
}

class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary(this.lib) : super(() async => throw StateError('unused'));
  final GxLibrary lib;
  @override
  Future<GxLibrary> load() async => lib;
}

const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n';

void main() {
  setUpAll(loadTestFonts);

  late FakeBackend fake;
  late AudioEngine engine;
  final tick = ValueNotifier(0);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  /// Three tracks, the first of them a path that is not on disk, already
  /// playing: the state the skip is a response to.
  Future<void> open(
    WidgetTester tester, {
    Duration duration = const Duration(minutes: 2),
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    fake = FakeBackend();
    engine = AudioEngine(
      backend: fake,
      onChanged: () => tick.value++,
      checkFiles: false,
    );
    final gone = GxTrack('/demo/gone.mp3', 'Gone')
      ..artist = 'Nobody'
      ..duration = const Duration(minutes: 2);
    final tracks = demoTracks(cover: cover);
    engine.playlist.add([gone, tracks[0], tracks[1]]);
    await engine.playIndex(0);
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: tick,
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(duration),
          palette: modernPalette,
          lyricsLoader: (_) async => GxLyrics.parse(_lrc),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // persist: true makes the page reach for the app support directory for its
  // tag file. A test has none, so without this the load fails and every frame
  // carries a banner about tag edits the test never made.
  setUpAll(stubPathProvider);

  testWidgets('a skipped file is named on the screen and struck through', (
    tester,
  ) async {
    await open(tester);
    expect(engine.playlist.current?.path, '/demo/gone.mp3');
    expect(
      find.byKey(const ValueKey('np-skip-notice')),
      findsNothing,
      reason: 'nothing has been skipped yet',
    );

    fake.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);
    // The sentence is not cancelled, the track is: the strike sits on the name
    // alone, and the words around it stay plain.
    final lead = find.text('${tr('Skipped')}: ');
    expect(lead, findsOneWidget);
    expect(tester.widget<Text>(lead).style?.decoration, isNull);
    final name = find.text('Nobody \u00b7 Gone');
    expect(name, findsOneWidget);
    expect(
      tester.widget<Text>(name).style?.decoration,
      TextDecoration.lineThrough,
      reason: 'the name is the dead thing in the line',
    );
    final mark = find.textContaining(tr('(file missing)'));
    expect(mark, findsOneWidget, reason: 'the words the queue list uses');
    expect(tester.widget<Text>(mark).style?.decoration, isNull);
    expect(
      engine.playlist.current?.path,
      '/demo/blue_hour.mp3',
      reason: 'the queue still moved on: the music did not stop',
    );
    expect(engine.lastSkipped?.path, '/demo/gone.mp3');
  });

  testWidgets('the notice clears when the next track starts', (tester) async {
    await open(tester);
    fake.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);

    await engine.playIndex(2);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('np-skip-notice')),
      findsNothing,
      reason: 'a notice about the transition, not a permanent mark',
    );
  });

  testWidgets('the player page says a track was skipped, and names it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final backend = FakeBackend();
    final gone = GxTrack('/demo/gone.mp3', 'Gone')
      ..artist = 'Nobody'
      ..duration = const Duration(minutes: 2);
    final tracks = demoTracks();
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: backend,
          persist: false,
          initialTracks: [gone, ...tracks],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('is not where the library says it is'),
      findsNothing,
      reason: 'nothing has been skipped yet',
    );

    // Playback has to be underway before an open can fail: a backend error is
    // the answer to a file it was told to play. Without this the walk is the
    // launch case - a restored queue nobody has pressed play on - where the
    // rows carry the strike and the notice would say the same thing twice.
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await tester.pumpAndSettle();

    backend.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();
    debugPrint('SKIP on the player page: '
        '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().where((t) => t.contains('Skipped')).join(' | ')}');
    expect(
      find.textContaining('Gone'),
      findsWidgets,
      reason: 'the sentence names the track the queue walked past',
    );
    expect(
      find.textContaining('is not where the library says it is'),
      findsOneWidget,
      reason: 'the player page used to say nothing at all when a file was '
          'missing and the queue moved on',
    );
  });

  testWidgets('a missing row in up next is marked and cannot be tapped', (
    tester,
  ) async {
    await open(tester);
    engine.playlist.tracks[2].missing = true;
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();

    final row = find.textContaining(tr('(file missing)'));
    expect(row, findsOneWidget, reason: 'the row says it cannot play');
    final tile = tester.widget<ListTile>(
      find.ancestor(of: row, matching: find.byType(ListTile)).first,
    );
    expect(tile.enabled, isFalse);
    expect(tile.onTap, isNull, reason: 'a dead row must not be selectable');

    final live = tester.widget<ListTile>(
      find
          .ancestor(of: find.text('Blue Hour'), matching: find.byType(ListTile))
          .first,
    );
    expect(live.enabled, isTrue, reason: 'the planted control: a row that plays');
    expect(live.onTap, isNotNull);
  });

  testWidgets('an unknown length reads as unknown, not as zero', (
    tester,
  ) async {
    // A track is loaded but its length has not arrived. Nothing on the row has
    // been measured yet, so both readouts say --:--: an elapsed 0:00 would be a
    // measurement that never happened. One rule, both sides.
    await open(tester, duration: Duration.zero);
    expect(engine.playlist.current, isNotNull);
    expect(find.text('--:--'), findsNWidgets(2), reason: 'unknown is not zero');
    expect(
      find.text('0:00'),
      findsNothing,
      reason: 'nothing has been measured yet, so no position is claimed',
    );

    // The genuine zero: nothing loaded at all.
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: AudioEngine(
            backend: FakeBackend(),
            onChanged: () {},
            checkFiles: false,
          ),
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(Duration.zero),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('--:--'),
      findsNWidgets(2),
      reason: 'with nothing loaded nothing is measured, and 0:00 would claim it',
    );
    expect(find.text('0:00'), findsNothing);
  });

  testWidgets('the notice does not move the lyrics', (tester) async {
    await open(tester);
    final line = find.text('Streetlights hum along the shore');
    expect(line, findsOneWidget);
    final before = tester.getTopLeft(line).dy;

    fake.emitError('Failed to open /demo/gone.mp3');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);

    final after = tester.getTopLeft(line).dy;
    expect(
      after,
      before,
      reason: 'news about the queue must not push the song down and back',
    );
  });

  testWidgets('with nothing playing the lyrics area says nothing', (
    tester,
  ) async {
    // The instruction to put an .lrc beside the track is about a track that
    // does not exist when nothing is loaded - the same defect as "Nothing
    // queued after this track" with an empty queue.
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: AudioEngine(
            backend: FakeBackend(),
            onChanged: () {},
            checkFiles: false,
          ),
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(Duration.zero),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('.lrc'), findsNothing);

    // The planted control: a track is playing and has no lyrics, so the
    // instruction is about a track that really is there and it stays.
    await open(tester);
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: tick,
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(const Duration(minutes: 2)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('.lrc'), findsOneWidget);
  });

  testWidgets('the queue list marks the name, not the whole line', (
    tester,
  ) async {
    // Same line, built by the queue list instead of the sheet. The row is much
    // wider, and width has nothing to do with it: one Text holding a Latin name
    // and an Arabic marker resolves its own order and one strike runs through
    // both.
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => GxL10n.lang = GxLang.en);
    final tracks = demoTracks(cover: cover);
    tracks[1].missing = true;
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: tracks,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final name = find.text('Alpha Trio \u00b7 Amber');
    expect(name, findsOneWidget);
    expect(
      tester.widget<Text>(name).style?.decoration,
      TextDecoration.lineThrough,
      reason: 'the name is the dead thing in the row',
    );
    final mark = find.textContaining(tr('(file missing)'));
    expect(mark, findsOneWidget);
    expect(
      tester.widget<Text>(mark).style?.decoration,
      isNull,
      reason: 'the words that say why are not cancelled with it',
    );
  });

  testWidgets('a queue that opens on several missing files says how many', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('gxskip');
    addTearDown(() => deleteTestDir(dir));
    final good = File(gx_path.join(dir.path, 'good.mp3'))
      ..writeAsBytesSync(File('test/fixtures/tagged.mp3').readAsBytesSync());
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          // The app's own rule, reached with a fake backend: the file is
          // checked before it is opened, so a queue of missing files is walked
          // in one go rather than one backend error at a time.
          checkFiles: true,
          initialTracks: [
            GxTrack('/demo/gone1.mp3', 'Gone One'),
            GxTrack('/demo/gone2.mp3', 'Gone Two'),
            GxTrack(good.path, 'Good'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gone One').last);
    await tester.pumpAndSettle();
    debugPrint('SKIP burst: '
        '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().where((t) => t.contains('Skipped')).join(' | ')}');
    expect(
      find.textContaining('Skipped 2 tracks'),
      findsOneWidget,
      reason: 'two files were passed over: the line counts them instead of '
          'naming only the first',
    );
  });

  test('the deck is empty only while no track in the queue could open', () async {
    final dir = Directory.systemTemp.createTempSync('gxdeck');
    addTearDown(() => deleteTestDir(dir));
    final real = File(gx_path.join(dir.path, 'real.mp3'))..writeAsStringSync('audio');
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: true,
    );
    engine.playlist.add([
      GxTrack(gx_path.join(dir.path, 'gone.mp3'), 'Gone'),
      GxTrack(real.path, 'Real'),
    ]);
    expect(engine.loadedTrack?.title, 'Gone',
        reason: 'a deck with a playable track in it is not empty');
    // Every file gone: nothing could open, so the deck is empty.
    for (final t in engine.playlist.tracks) {
      t.missing = true;
    }
    expect(engine.loadedTrack, isNull);
    // The file comes back without the person doing anything - a rescan, a drive
    // that reconnects. The answer is read from the queue, so it is right again
    // with nothing to clear.
    for (final t in engine.playlist.tracks) {
      t.missing = false;
    }
    expect(
      engine.loadedTrack?.title,
      'Gone',
      reason: 'a stored flag would still say the deck is empty here',
    );
  });

  test('a run of skips is reported once, and a rescan does not repeat it',
      () async {
    final dir = Directory.systemTemp.createTempSync('gxrun');
    addTearDown(() => deleteTestDir(dir));
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: true,
    );
    var runs = 0;
    var lastCount = 0;
    engine.onSkipRunEnded = (n, _, exhausted) {
      runs++;
      lastCount = n;
    };
    engine.playlist.add([
      GxTrack(gx_path.join(dir.path, 'gone1.mp3'), 'Gone One'),
      GxTrack(gx_path.join(dir.path, 'gone2.mp3'), 'Gone Two'),
    ]);
    await engine.playIndex(0);
    expect(runs, 1, reason: 'one run, one line');
    expect(lastCount, 2, reason: 'both files were passed over');

    // The files come back - a rescan, a drive reconnected - with nothing played
    // and nothing pressed. The line described a past run; it must not appear
    // again, and it must not be needed again.
    for (final t in engine.playlist.tracks) {
      t.missing = false;
    }
    expect(runs, 1, reason: 'the queue changing is not a new run of skips');
  });

  testWidgets('a queue where every file is missing still says how many', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          checkFiles: true,
          initialTracks: [
            GxTrack('/demo/gone1.mp3', 'Gone One'),
            GxTrack('/demo/gone2.mp3', 'Gone Two'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gone One').last);
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('now-playing-strip'));
    expect(strip, findsOneWidget);
    expect(
      find.descendant(of: strip, matching: find.text('Gone Two')),
      findsNothing,
      reason: 'the strip names the loaded track, and none is loaded',
    );
    // Not "GexoPlayer ready": that is the strip's sentence before anything has
    // played, and it is the least useful thing it could say in the place a
    // person goes to find out what happened to their queue.
    expect(
      find.descendant(
        of: strip,
        matching: find.text(tr('None of these files can play')),
      ),
      findsOneWidget,
      reason: 'the queue is full of files that are not there, and it says so',
    );
    expect(
      find.descendant(of: strip, matching: find.text(tr('GexoPlayer ready'))),
      findsNothing,
    );
    // Paused with a track loaded still names it: the file is in the deck.
    expect(
      find.textContaining('Gone One'),
      findsWidgets,
      reason: 'the queue rows still show what was passed over',
    );
    // Nothing played, so the sentence is not the one for a queue that walked
    // past a file and carried on. "Skipped 2 tracks" describes playback that
    // moved on; here it stopped, and the person is at a wall.
    expect(
      find.textContaining(tr(
        'None of the {} tracks in this queue can play: their files are not '
        'where the library says they are.',
      ).replaceFirst('{}', '2')),
      findsOneWidget,
      reason: 'the wall case says nothing played, in those words',
    );
    expect(find.textContaining(tr('Skipped 2 tracks')), findsNothing,
        reason: 'a skip that never happened is not described as one');

    // The wall offers the one action it has, and only from a tap.
    expect(find.text(tr('Remove them')), findsOneWidget);
    await tester.tap(find.text(tr('Remove them')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gone One'), findsNothing,
        reason: 'the rows that cannot play are gone from the queue');
    expect(find.textContaining('Gone Two'), findsNothing);
    expect(
      find.textContaining(trRemovedUnplayable(2)),
      findsOneWidget,
      reason: 'and it says what it did',
    );
  });

  // A save can shorten the saved playlist: the wall's action leaves an empty
  // queue, and saving that empties the list it came from. The person's list got
  // smaller, and the screen has to say so - the notice about the queue is not
  // the notice about their playlist.
  testWidgets('a save that shortens the playlist says how much it dropped', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('gexo-save-');
    addTearDown(() => deleteTestDir(dir));
    final g1 = gx_path.join(dir.path, 'gone-1.mp3');
    final g2 = gx_path.join(dir.path, 'gone-2.mp3');
    final lib = GxLibrary()
      ..entries[g1] = GxEntry(g1, 'Gone One', durationMs: 60000)
      ..entries[g2] = GxEntry(g2, 'Gone Two', durationMs: 60000);
    final p = lib.createPlaylist('Road Trip', paths: [g1, g2])!;
    final fake = FakeBackend();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [g1, g2]
              ..index = 0
              ..playlistId = p.id,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $g1');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $g1');
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Remove them')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('queue-save')));
    await tester.pumpAndSettle();
    expect(p.paths, isEmpty, reason: 'the queue was empty when it was saved');
    expect(
      find.textContaining(
        trSavedShorter('Road Trip', 2),
      ),
      findsOneWidget,
      reason: 'the list got smaller and the save says so',
    );
  });

  // A snackbar action is the kind of control that is easy to leave unreachable
  // without a pointer, and this one is the only way out of a queue where
  // nothing can play. Nothing found: it is in the traversal, and Enter presses
  // it. The test is the deliverable either way - a control that only a mouse
  // can reach is invisible to everyone who does not use one.
  testWidgets('the wall action is reachable and pressable from the keyboard', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('gexo-kbd-');
    addTearDown(() => deleteTestDir(dir));
    final gone = gx_path.join(dir.path, 'gone.mp3');
    final lib = GxLibrary()
      ..entries[gone] = GxEntry(gone, 'Gone One', durationMs: 60000);
    final fake = FakeBackend();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [gone]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    expect(find.text(tr('Remove them')), findsOneWidget);

    // Tab until the action holds focus, then press it. A cap rather than a
    // fixed count: the point is that it is reachable, not how many stops away.
    var reached = false;
    for (var i = 0; i < 60 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final ctx = FocusManager.instance.primaryFocus?.context;
      reached = ctx != null &&
          (ctx.widget is SnackBarAction ||
              ctx.findAncestorWidgetOfExactType<SnackBarAction>() != null);
    }
    expect(reached, isTrue,
        reason: 'the only way out of a dead queue has to be reachable from '
            'the keyboard, or it exists for mouse users only');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('Gone One'), findsNothing,
        reason: 'Enter presses the action, and the dead row goes');
  });

  // The library was reachable only from the two empty states - an empty queue
  // and an empty playlist - so a person whose files had moved had to empty
  // their queue to get at a rescan. The menu opens it at any time now.
  testWidgets('the library opens from the menu with a queue on screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('gexo-lib-');
    addTearDown(() => deleteTestDir(dir));
    final here = File(gx_path.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final lib = GxLibrary()
      ..entries[here.path] = GxEntry(here.path, 'Here', durationMs: 60000);
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [here.path]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Here'), findsWidgets,
        reason: 'the queue has a track in it, so the empty state is not there');
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Open the library')).first);
    await tester.pumpAndSettle();
    expect(find.byType(LibraryPage), findsOneWidget,
        reason: 'the library opens with a queue on screen');
  });

  // "Add folder" called the platform picker directly, which made it the one
  // folder route no test could reach - and therefore the one that would break
  // without anyone noticing. It takes the same injectable hook the scan does.
  testWidgets('add folder from the menu takes the injected picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('gexo-addfolder-');
    addTearDown(() => deleteTestDir(dir));
    File(gx_path.join(dir.path, 'one.mp3')).writeAsBytesSync([0, 1, 2]);
    File(gx_path.join(dir.path, 'two.mp3')).writeAsBytesSync([0, 1, 2]);
    var asked = 0;
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          checkFiles: false,
          pickFolder: () async {
            asked++;
            return listedFolder(dir);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The quick add is the one way to add: while its plus is in the header the
    // three-dot menu does not carry these two rows at all.
    await tester.tap(find.byKey(const ValueKey('quick-add-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-add-folder')));
    await tester.pump();
    expect(asked, 1, reason: 'the folder came from the hook, not the platform');
    // The folder and its listing now come from the one source, so this route is
    // reachable end to end: the picker answers "which folder", the same answer
    // says "what is in it", and the tracks are built from that. No listing is
    // begun from the test's clock, so nothing here needs real time let through.
  });

  // The empty answer, told apart. A cancelled pick is not a failure: the person
  // chose nothing, so nothing was added and nothing is wrong - a sentence here
  // would report a problem that did not happen. A folder with no path is a
  // different answer and gets its own sentence, because the thing to do about
  // it is different too.
  testWidgets('a cancelled folder pick adds nothing and says nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    var asked = 0;
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: false,
          initialTracks: const [],
          libraryStore: _MemoryLibrary(lib),
          pickFolder: () async {
            asked++;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('empty-scan-folder')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(asked, 1, reason: 'the route asked the one source, once');
    expect(
      find.byType(SnackBar),
      findsNothing,
      reason: 'cancelling is not an error, and nothing happened to report',
    );
    expect(lib.entries, isEmpty, reason: 'a cancelled pick indexes nothing');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a cancelled folder pick from the menu says nothing either', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    var asked = 0;
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: false,
          initialTracks: const [],
          libraryStore: _MemoryLibrary(lib),
          pickFolder: () async {
            asked++;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The quick add is the one way to add: while its plus is in the header the
    // three-dot menu does not carry these two rows at all.
    await tester.tap(find.byKey(const ValueKey('quick-add-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick-add-folder')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(asked, 1, reason: 'the route asked the one source, once');
    expect(find.byType(SnackBar), findsNothing);
    expect(lib.entries, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a folder with no path gets its own sentence', (tester) async {
    // A content:// folder is a real choice with nothing to walk. It is not a
    // cancellation and not a permission problem: the app has to say which of
    // the three it is, because the next thing the person does depends on it.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: false,
          initialTracks: const [],
          libraryStore: _MemoryLibrary(lib),
          pickFolder: () async =>
              throw GxFolderUnwalkable(Uri.parse('content://tree/1')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('empty-scan-folder')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text(tr('That folder cannot be opened from here. Choose one on this '
          'device.')),
      findsOneWidget,
    );
    expect(lib.entries, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  // The whole path a person takes: their file is gone, it comes back, and they
  // ask for a rescan. Menu, library, the scan button - and the row they were
  // looking at stops saying the file is gone, while they are looking at it.
  testWidgets('a scan from the library un-strikes the row it found', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final dir = Directory.systemTemp.createTempSync('gexo-rescan-');
    addTearDown(() => deleteTestDir(dir));
    final gone = gx_path.join(dir.path, 'gone.mp3');
    final lib = GxLibrary()
      ..entries[gone] = GxEntry(gone, 'Gone One', durationMs: 60000);
    final fake = FakeBackend();
    await pumpFresh(
      tester,
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          pickFolder: () async => listedFolder(dir),
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [gone]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('(file missing)')), findsOneWidget,
        reason: 'the launch found nothing, and the row says so');

    // The file comes back, and the person asks for a rescan.
    File(gone).writeAsBytesSync([0, 1, 2]);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Open the library')).first);
    await tester.pumpAndSettle();
    final scan = find.byTooltip(tr('Add folder to library'));
    expect(scan, findsOneWidget, reason: 'the library offers a scan');
    // The listing is injected, but the tags are still read for real, and I/O
    // begun inside the test's clock never advances: the tap runs in real time.
    await tester.runAsync(() async {
      await tester.tap(scan);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(lib.isPresent(gone), isTrue,
        reason: 'the scan looked, and the index says the file is there');
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('(file missing)')), findsNothing,
        reason: 'the row the person was looking at stops saying it is gone');
  });

  testWidgets('the notice appears on the shipped file check', (tester) async {
    // The shipped build runs with checkFiles on, and that check catches a
    // missing file before the backend ever sees it. A test that only drives the
    // backend error covers the branch the app does not take.
    final dir = Directory.systemTemp.createTempSync('gexo-skip-');
    addTearDown(() => deleteTestDir(dir));
    final real = File(gx_path.join(dir.path, 'real.mp3'))..writeAsStringSync('audio');
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final shipped = AudioEngine(
      backend: FakeBackend(),
      onChanged: () => tick.value++,
      checkFiles: true,
    );
    shipped.playlist.add([
      GxTrack(gx_path.join(dir.path, 'not-there.mp3'), 'Not There')..artist = 'Nobody',
      GxTrack(real.path, 'Real')..artist = 'Somebody',
    ]);
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: shipped,
          changes: tick,
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(const Duration(minutes: 2)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await shipped.playIndex(0);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('np-skip-notice')), findsOneWidget);
    expect(find.textContaining('Not There'), findsWidgets);
    expect(shipped.playlist.current?.path, real.path);
  });

  testWidgets('a library row that cannot play is marked and does not open', (
    tester,
  ) async {
    // On this screen the row is a control, not only a label: a struck row that
    // still opens a player which then fails is the same lie one step in. The
    // mark and the tap have to agree, and "Remove missing" is the action that
    // lives on this screen for exactly this row.
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    lib.entries['/m/a/1.mp3'] = GxEntry('/m/a/1.mp3', 'Blue Hour')
      ..artist = 'Gexo Quartet'
      ..album = 'Tone Poems';
    lib.entries['/m/a/2.mp3'] = GxEntry('/m/a/2.mp3', 'Gone Track')
      ..artist = 'Gexo Quartet'
      ..album = 'Tone Poems';
    lib.noteMissing('/m/a/2.mp3');
    final played = <String>[];
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          coverLoader: (_) async => null,
          onChanged: () {},
          onPlay: (t, _) async => played.addAll(t.map((x) => x.path)),
          onAdd: (_) async {},
          onPlayNext: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();

    final name = find.text('Gone Track');
    expect(name, findsOneWidget);
    expect(
      tester.widget<Text>(name).style?.decoration,
      TextDecoration.lineThrough,
      reason: 'the name is the dead thing',
    );
    final mark = find.textContaining(tr('(file missing)'));
    expect(mark, findsOneWidget);
    expect(tester.widget<Text>(mark).style?.decoration, isNull);

    final dead = tester.widget<ListTile>(
      find.ancestor(of: name, matching: find.byType(ListTile)).first,
    );
    expect(dead.onTap, isNull, reason: 'a row that cannot play does not open');

    // The planted control: the row that can play still does.
    final live = tester.widget<ListTile>(
      find
          .ancestor(of: find.text('Blue Hour'), matching: find.byType(ListTile))
          .first,
    );
    expect(live.onTap, isNotNull);
    await tester.tap(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    // The row plays the album from there, so the rest of the list follows; what
    // matters is that the tap reached the row that can play.
    expect(played.first, '/m/a/1.mp3');
  });
}
