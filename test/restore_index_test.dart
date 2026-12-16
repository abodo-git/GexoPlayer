// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:path/path.dart' as p;

import 'support.dart';
import 'support/log_cleanup.dart';

// The saved queue is a list of paths. The index is the only thing that knows
// how long those files are, and a restore that rebuilds the queue without it
// produces a queue whose every length is unknown - which the header then had
// to render as a zero. These tests pin the queue to the index instead.
//
// In-memory stores on purpose: a widget test's clock never runs a file read to
// completion, so a test that waits on one proves nothing about the page.

class _MemoryState extends StateStore {
  _MemoryState(this.state)
      : super(file: null);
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

void main() {
  var notifies = 0;
  const a = '/library/Blue Hour.mp3';
  const b = '/library/Amber.flac';

  GxLibrary indexed() => GxLibrary()
    ..entries[a] = GxEntry(a, 'Blue Hour', durationMs: 180000)
    ..entries[b] = GxEntry(b, 'Amber', durationMs: 240000);

  // persist: true makes the page reach for the app support directory for its
  // tag file. A test has none, so without this the load fails and every frame
  // carries a banner about tag edits the test never made.
  setUpAll(stubPathProvider);

  test('a restored track takes its length from the index, not the disk',
      () async {
    final lib = indexed();
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.restore(
      GxPlayerState()..tracks = [a, '/library/never-scanned.mp3'],
      resolve: (p) => lib.entries[p]?.toTrack() ?? GxTrack.fromPath(p),
    );
    expect(e.playlist.tracks[0].duration, const Duration(minutes: 3));
    expect(e.playlist.tracks[0].metaLoaded, isTrue,
        reason: 'an indexed track is complete; nothing needs reading');
    // A path the index has never seen still comes back bare, and is left for
    // the background read to fill in.
    expect(e.playlist.tracks[1].duration, isNull);
  });

  testWidgets('the restored queue is complete when it first appears',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          stateStore: _MemoryState(GxPlayerState()..tracks = [a, b]),
          libraryStore: _MemoryLibrary(indexed()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final header =
        tester.widget<Text>(find.byKey(const ValueKey('queue-total')));
    expect(header.data, '${trTracks(2)}  \u00b7  7:00',
        reason: 'both lengths are in the index; neither needs a file read');
  });

  // The saved queue is the last good state. The disk can move on while the
  // window is closed, and a queue drawn as playable that skips every row the
  // moment play is pressed is that old state presented as the current one.
  test('a restored queue marks the rows whose files are gone, and drops none',
      () async {
    const gonePath = '/library/gone.mp3';
    final lib = indexed();
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.restore(
      GxPlayerState()..tracks = [a, b, gonePath],
      resolve: (p) => lib.entries[p]?.toTrack() ?? GxTrack.fromPath(p),
    );
    final gone = await e.markMissingFiles(exists: (p) => p != gonePath);
    expect(gone, 1);
    expect(e.playlist.tracks[0].missing, isFalse);
    expect(e.playlist.tracks[1].missing, isFalse);
    expect(e.playlist.tracks[2].missing, isTrue);
    expect(e.playlist.tracks, hasLength(3),
        reason: 'a row that cannot play is marked, not taken away');
  });

  test('the disk is not asked when the platform has no file check', () async {
    final e = AudioEngine(
      backend: FakeBackend(),
      checkFiles: false,
      onChanged: () {},
    );
    await e.restore(GxPlayerState()..tracks = [a]);
    final gone = await e.markMissingFiles(
      exists: (p) => throw StateError('asked the disk with the check off'),
    );
    expect(gone, 0);
    expect(e.playlist.tracks.single.missing, isFalse);
  });

  testWidgets('a queue whose files went while it was closed says so at launch',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()..tracks = ['/library/gone-1.mp3', '/library/gone-2.mp3'],
          ),
          libraryStore: _MemoryLibrary(indexed()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(tr('(file missing)')),
      findsNWidgets(2),
      reason: 'nothing has been played, and the queue already says it',
    );
    final header =
        tester.widget<Text>(find.byKey(const ValueKey('queue-total')));
    expect(header.data, '${trTracks(2)}  \u00b7  2 ${tr('missing')}',
        reason: 'a total of 0:00 would read as two zero-length tracks');
  });

  // The restored track is opened without playback, so the backend's failure to
  // open it is the news that the saved track is gone - not an invitation to
  // start the next one, and not a reason to move the person's selection. They
  // left the app on a track; at launch nothing has been asked for, so nothing
  // gets resolved. The press resolves it.
  testWidgets('a saved track that is gone is left where it is, and play moves it',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('gx_restore_play');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final gone = p.join(dir.path, 'gone.mp3');
    final lib = GxLibrary()
      ..entries[here.path] = GxEntry(here.path, 'Here', durationMs: 120000)
      ..entries[gone] = GxEntry(gone, 'Gone One', durationMs: 60000);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [gone, here.path]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.isPlaying, isFalse, reason: 'nothing was playing at launch');
    expect(fake.openLog, [gone], reason: 'only the saved track was opened');

    // What a real backend does when the file it was told to open is not there.
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();

    expect(fake.openLog, [gone],
        reason: 'a launch resolves nothing: no second file was opened');
    expect(fake.isPlaying, isFalse,
        reason: 'the person opened a window; they did not press play');
    expect(find.textContaining(tr('Skipped')), findsNothing,
        reason: 'the strike on the row already says the file is gone');
    expect(find.textContaining(tr('(file missing)')), findsNWidgets(2),
        reason: 'the row they left the app on is struck, and the strip that '
            'names the same track carries the same mark');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('now-playing-strip')),
        matching: find.textContaining(tr('(file missing)')),
      ),
      findsOneWidget,
      reason: 'the strip is the largest line on the screen and it names the '
          'same track: it cannot say the file is fine while the row below '
          'says it is gone',
    );

    // The press is what resolves it, and the line is the answer to the press.
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    expect(fake.openLog.last, here.path,
        reason: 'the queue moves on to a row that can play');
    expect(fake.isPlaying, isTrue, reason: 'they pressed play; it plays');
    expect(find.textContaining(tr('Skipped')), findsOneWidget,
        reason: 'the notice names what the press passed over');
  });

  // The mark adds words to the widest line of the screen, at the narrowest
  // window the app allows and the largest text it supports. The name is the
  // part that gives way: it ellipsizes, the mark stays whole.
  testWidgets('the mark fits the strip at 360 with 2x text', (tester) async {
    final dir = Directory.systemTemp.createTempSync('gx_restore_fit');
    addTearDown(() => deleteTestDir(dir));
    final gone = p.join(dir.path, 'gone.mp3');
    // The queue needs something that can play, or the strip says the app is
    // ready instead of naming the track that is gone.
    final other = File(p.join(dir.path, 'other.mp3'))..writeAsBytesSync([0, 1, 2]);
    const long =
        'A Very Long Track Name That Has No Intention Of Fitting In One Line';
    final lib = GxLibrary()..entries[gone] = GxEntry(gone, long);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
            backend: fake,
            persist: true,
            checkFiles: true,
            stateStore: _MemoryState(
              GxPlayerState()
                ..tracks = [gone, other.path]
                ..index = 0,
            ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('now-playing-strip'));
    expect(strip, findsOneWidget, reason: 'the narrow window keeps the strip');
    expect(
      find.descendant(
        of: strip,
        matching: find.textContaining(tr('(file missing)')),
      ),
      findsOneWidget,
    );
    // An overflow in a widget test is a thrown exception, so reaching here is
    // the assertion that the mark and the name share the line at 360 and 2x.
    expect(tester.takeException(), isNull);
  });

  // The now-playing screen names the same track in the largest words the app
  // draws. The queue under it says "(file missing)"; a title that did not would
  // deny it there, and this is the screen a person opens to look at the track.
  testWidgets('the now-playing screen marks a track whose file is gone', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('gx_restore_np');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final gone = p.join(dir.path, 'gone.mp3');
    final lib = GxLibrary()
      ..entries[here.path] = GxEntry(here.path, 'Here', durationMs: 120000)
      ..entries[gone] = GxEntry(gone, 'Gone One', durationMs: 60000);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [gone, here.path]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('now-playing-strip')));
    await tester.pumpAndSettle();
    expect(find.textContaining(tr('(file missing)')), findsWidgets,
        reason: 'the title of the track whose file is gone says so');
    expect(tester.takeException(), isNull,
        reason: 'and the mark fits beside a long name at 360 with 2x text');
  });

  // The index is the other place that answers "is this file there": it draws
  // the library's rows and the missing count beside every saved playlist. A
  // launch that marked two rows in the queue and left the index believing both
  // were fine made the two disagree, and the library was the one that was
  // wrong.
  testWidgets('a launch writes what it found into the index too', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('gx_restore_index2');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final gone1 = p.join(dir.path, 'gone-1.mp3');
    final gone2 = p.join(dir.path, 'gone-2.mp3');
    final lib = GxLibrary()
      ..entries[here.path] = GxEntry(here.path, 'Here', durationMs: 120000)
      ..entries[gone1] = GxEntry(gone1, 'Gone One', durationMs: 60000)
      ..entries[gone2] = GxEntry(gone2, 'Gone Two', durationMs: 60000);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [gone1, gone2, here.path]
              ..index = 0,
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    fake.emitError('Failed to open $gone1');
    await tester.pumpAndSettle();
    expect(lib.entries[gone1]!.missing, isTrue,
        reason: 'the track the backend failed on');
    expect(lib.entries[gone2]!.missing, isTrue,
        reason: 'the one the launch found and nobody played');
    expect(lib.entries[here.path]!.missing, isFalse,
        reason: 'the file that is there is not written down as gone');
  });

  // Opening a playlist is the other way a queue arrives, and it arrived
  // unlooked at: the walk only finds what it passes over, so two dead files in
  // the middle of a playlist showed as playable until something played past
  // them. The queue is checked when it arrives, the same way a restored one is.
  test('a queue that arrives is checked before anything plays', () async {
    final dir = Directory.systemTemp.createTempSync('gx_arrive');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final gone = p.join(dir.path, 'gone.mp3');
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.replaceAndPlay([
      GxTrack(here.path, 'Here'),
      GxTrack(gone, 'Gone One'),
      GxTrack(here.path, 'Here Again'),
    ], 0);
    // The check is sliced, so it lands over the next few event-loop turns.
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(e.playlist.tracks[1].missing, isTrue,
        reason: 'the dead file in the middle is marked before it is played');
    expect(e.playlist.tracks[0].missing, isFalse);
    expect(e.playlist.tracks[2].missing, isFalse);
  });

  // The index is written from the queue's marks, and the page needs to know
  // when there is news without walking the queue on every position tick. The
  // engine's own version is that signal.
  test('the queue says when its missing flags have changed', () async {
    final dir = Directory.systemTemp.createTempSync('gx_version');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.replaceAndPlay([GxTrack(here.path, 'Here')], 0);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(e.missingVersion, 0,
        reason: 'a file that is there is not news for the index');
    await e.replaceAndPlay([
      GxTrack(here.path, 'Here'),
      GxTrack(p.join(dir.path, 'gone.mp3'), 'Gone'),
    ], 0);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(e.missingVersion, greaterThan(0),
        reason: 'a mark the queue made is news the index has to hear');
  });

  // A scan looks at the disk; the queue does not. Without the queue adopting
  // what the scan found, the older flag outlives the newer truth: the file comes
  // back, the index records it, and the next change anywhere in the queue writes
  // the old flag back over it.
  test('a scan that finds a file clears the queue\'s mark for it', () async {
    final dir = Directory.systemTemp.createTempSync('gx_scan_back');
    addTearDown(() => deleteTestDir(dir));
    final back = File(p.join(dir.path, 'back.mp3'))..writeAsBytesSync([0, 1, 2]);
    final still = p.join(dir.path, 'still-gone.mp3');
    final lib = GxLibrary()
      ..entries[back.path] = GxEntry(back.path, 'Back', durationMs: 60000)
      ..entries[still] = GxEntry(still, 'Still Gone', durationMs: 60000);
    // Both were marked when the launch looked and found nothing.
    lib.entries[back.path]!.missing = true;
    lib.entries[still]!.missing = true;
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.restore(
      GxPlayerState()..tracks = [back.path, still],
      resolve: (p) => lib.entries[p]?.toTrack() ?? GxTrack.fromPath(p),
    );
    e.playlist.tracks[0].missing = true;
    e.playlist.tracks[1].missing = true;

    // The file comes back, and a scan is run over the folder.
    await lib.scan(Directory(dir.path));
    expect(lib.entries[back.path]!.missing, isFalse,
        reason: 'the scan looked at the disk and found it');
    final before = e.missingVersion;
    // What the page does after a successful scan.
    e.clearMarksWhere(lib.isPresent);
    expect(e.playlist.tracks[0].missing, isFalse,
        reason: 'the queue adopts what the scan found');
    expect(e.playlist.tracks[1].missing, isTrue,
        reason: 'a file the scan did not find stays marked');
    expect(e.missingVersion, greaterThan(before),
        reason: 'the index hears about it, or the next change overwrites the '
            'newer truth with the older flag');
  });

  // The negative case, and the one that matters more than the fix it guards: a
  // scan that finds nothing at all - a drive that is not plugged in, a folder on
  // a network share that dropped - must leave every mark standing. An optimistic
  // scan would make the app forget a file that really is gone, which is worse
  // than the defect it fixed: saying everything is fine because nothing was
  // looked at.
  test('a scan that finds nothing leaves every mark standing', () async {
    final dir = Directory.systemTemp.createTempSync('gx_scan_nothing');
    addTearDown(() => deleteTestDir(dir));
    final a = p.join(dir.path, 'a.mp3');
    final b = p.join(dir.path, 'b.mp3');
    final lib = GxLibrary()
      ..entries[a] = GxEntry(a, 'A', durationMs: 60000)
      ..entries[b] = GxEntry(b, 'B', durationMs: 60000);
    lib.entries[a]!.missing = true;
    lib.entries[b]!.missing = true;
    final e = AudioEngine(backend: FakeBackend(), onChanged: () {});
    await e.restore(
      GxPlayerState()..tracks = [a, b],
      resolve: (p) => lib.entries[p]?.toTrack() ?? GxTrack.fromPath(p),
    );
    e.playlist.tracks[0].missing = true;
    e.playlist.tracks[1].missing = true;

    // A folder that is not there at all.
    await lib.scan(Directory(p.join(dir.path, 'not-mounted')));
    e.clearMarksWhere(lib.isPresent);
    expect(e.playlist.tracks[0].missing, isTrue,
        reason: 'a scan of a folder that is not there proves nothing');
    expect(e.playlist.tracks[1].missing, isTrue);

    // A folder that is there and holds nothing.
    await lib.scan(dir);
    e.clearMarksWhere(lib.isPresent);
    expect(e.playlist.tracks[0].missing, isTrue,
        reason: 'a scan that found nothing is not a scan that found them');
    expect(e.playlist.tracks[1].missing, isTrue);
  });

  // The mark has to be the disk's answer, not a paint-over: a queue whose files
  // are all there must come out clean, and a mixed queue has to mark exactly the
  // rows that are gone. One file really on disk, two really not.
  testWidgets('only the rows whose files are gone are marked', (tester) async {
    final dir = Directory.systemTemp.createTempSync('gx_restore_mixed');
    addTearDown(() => deleteTestDir(dir));
    final here = File(p.join(dir.path, 'here.mp3'))..writeAsBytesSync([0, 1, 2]);
    final lib = GxLibrary()..entries[here.path] = GxEntry(here.path, 'Here');
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          checkFiles: true,
          stateStore: _MemoryState(
            GxPlayerState()
              ..tracks = [
                here.path,
                p.join(dir.path, 'gone-1.mp3'),
                p.join(dir.path, 'gone-2.mp3'),
              ],
          ),
          libraryStore: _MemoryLibrary(lib),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(tr('(file missing)')),
      findsNWidgets(2),
      reason: 'the file that is there is not marked, and the two that are not '
          'are - a mark on every row would be a paint-over',
    );
    final header =
        tester.widget<Text>(find.byKey(const ValueKey('queue-total')));
    expect(header.data, '${trTracks(3)}  \u00b7  2 ${tr('missing')}');
  });

  // A walk of one existsSync per track is a stall on a slow path, so it is
  // sliced with the event loop let through between slices. Counted by the
  // notifications: a single-shot walk reports once, a sliced one reports per
  // slice, which is also what makes the rows light up as answers come back.
  test('the walk is sliced and lets the event loop through', () async {
    final e = AudioEngine(backend: FakeBackend(), onChanged: () => notifies++);
    await e.restore(
      GxPlayerState()..tracks = List.generate(450, (i) => '/q/t$i.mp3'),
    );
    notifies = 0;
    var turned = false;
    Timer.run(() => turned = true);
    final gone = await e.markMissingFiles(exists: (p) => false, chunk: 200);
    expect(gone, 450);
    expect(notifies, 3, reason: '450 tracks in slices of 200 is three slices');
    expect(turned, isTrue,
        reason: 'a slice that never yields is the stall it was sliced to avoid');
  });
}
