import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'support/folder_listing.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

// An edit to a playlist is saved on a 1 s debounce. Android can kill a
// backgrounded app without running dispose, so what the debounce still holds
// at that moment is lost. Leaving the app must write it out, now.
bool _samePaths(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  late Directory tmp;
  late File file;
  setUp(() {
    resetInputState();
    tmp = Directory.systemTemp.createTempSync('gxflush');
    file = File(p.join(tmp.path, 'library.json'));
  });
  tearDown(() => deleteTestDir(tmp));

  GxLibrary library() {
    final l = GxLibrary();
    for (final t in demoTracks()) {
      l.entries[t.path] = GxEntry(t.path, t.title)
        ..artist = t.artist
        ..durationMs = t.duration?.inMilliseconds;
    }
    l.createPlaylist(
      'Morning',
      paths: ['/demo/blue_hour.mp3', '/demo/amber.flac'],
      id: 'pl-a',
    );
    return l;
  }

  // File IO needs the real zone: a write started under the test's fake clock
  // never gets its continuations run, so the lifecycle event is sent from
  // inside runAsync as well.
  /// The order on disk, or null if nothing is there.
  ///
  /// With [send] the lifecycle event is delivered first and the wait then polls
  /// for the file instead of sleeping a fixed 250 ms. The flush is
  /// fire-and-forget - `_writeLibrary` starts it with `unawaited` - so a fixed
  /// wait is a test that fails on a loaded machine and passes on an idle one,
  /// which is exactly what happened: this file came back red once in a gate run
  /// and green on the re-run of the same tree. Polling still fails when the flush
  /// never happens, and it also means the test cannot end while a write is in
  /// flight, so a teardown can no longer delete the directory out from under one
  /// (the gate's log had a PathNotFoundException renaming library.json.tmp in a
  /// directory the previous test's teardown had already removed).
  ///
  /// Without [send] the wait stays fixed and short: that call is the instrument
  /// check, asserting that the debounce is still holding the edit and nothing has
  /// been written yet.
  Future<List<String>?> savedOrder(
    WidgetTester tester, {
    AppLifecycleState? send,
    bool poll = false,
  }) async {
    return tester.runAsync<List<String>?>(() async {
      if (send != null) {
        tester.binding.handleAppLifecycleStateChanged(send);
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!file.existsSync() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      } else if (poll) {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!file.existsSync() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (!file.existsSync()) return null;
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pls = j['playlists'] as List;
      final a = pls.cast<Map<String, dynamic>>().firstWhere(
        (p) => p['id'] == 'pl-a',
      );
      return (a['paths'] as List).cast<String>();
    });
  }

  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    testWidgets('a reorder is on disk when the app goes ${state.name}, '
        'without waiting for the debounce', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final lib = library();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
            libraryStore: GxLibraryStore(() async => file),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('playlist-chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr('Playlist actions')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit tracks'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('edit-0-/demo/blue_hour.mp3')),
      );
      await tester.pumpAndSettle();
      // Sent as separate down and up events rather than a press-and-release
      // with the modifier held: the simulator can split that into messages the
      // framework drops, and the failure then looks like a missing edit.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      final moved = ['/demo/amber.flac', '/demo/blue_hour.mp3'];
      await waitFor(
        tester,
        () => _samePaths(lib.playlistById('pl-a')!.paths, moved),
        reason: 'the keyboard move to reach the playlist',
      );

      // Instrument check: the debounce is still holding it, nothing on disk.
      expect(await savedOrder(tester), isNull, reason: 'debounce pending');

      final onDisk = await savedOrder(tester, send: state);
      debugPrint('FLUSH ${state.name}: on disk = $onDisk');
      expect(onDisk, moved, reason: 'saved on leaving the app');
    });
  }

  // persist: true makes the page reach for the app support directory for its
  // tag file. A test has none, so without this the load fails and every frame
  // carries a banner about tag edits the test never made.
  setUpAll(stubPathProvider);

  testWidgets('a play goes to the library that loaded, not the startup copy', (
    tester,
  ) async {
    final startup = GxLibrary();
    final loaded = library();
    final track = demoTracks().first;
    final store = _SlowLoad(() async => file, loaded);
    final fake = FakeBackend();
    await tester.pumpWidget(MaterialApp(home: PlayerPage(
      backend: fake,
      checkFiles: false,
      persist: true,
      initialLibrary: startup,
      libraryStore: store,
      stateStore: _RestoredQueue(GxPlayerState()
        ..tracks = [track.path]
        ..index = 0),
    )));
    store.finish();
    await tester.pumpAndSettle();
    expect(fake.opened, track.path);
    await tester.tap(find.byIcon(Icons.play_circle_fill));
    await tester.pumpAndSettle();
    expect(fake.isPlaying, isTrue);
    fake.emitPosition(const Duration(seconds: 31));
    await tester.pump();
    expect(loaded.plays, {track.path: 1});
    expect(startup.plays, isEmpty);
  });

  testWidgets('an edit made while the library is still loading is not thrown '
      'away when the load lands', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = library();
    // The load the page starts at launch, still in flight: the store holds the
    // write gate for the whole of it, which is what makes the flush below a
    // write that is refused rather than a write that happens.
    final store = _SlowLoad(() async => file, library());
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          stateStore: StateStore(file: null),
          initialTracks: demoTracks(),
          initialLibrary: lib,
          libraryStore: store,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-0-/demo/blue_hour.mp3')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final moved = ['/demo/amber.flac', '/demo/blue_hour.mp3'];
    await waitFor(
      tester,
      () => _samePaths(lib.playlistById('pl-a')!.paths, moved),
      reason: 'the keyboard move to reach the playlist',
    );

    // Leaving the app while the file is being read: the write is refused, and
    // the edit is still only in memory.
    expect(
      await savedOrder(tester, send: AppLifecycleState.paused),
      isNull,
      reason: 'nothing may be written while the file is still being read',
    );

    // The load lands. On the tree before this test the loaded library replaced
    // the session's copy and the pending flag was already cleared, so the
    // reorder stayed on screen until the next rebuild and then vanished.
    store.finish();
    await tester.pump();
    await tester.pump();
    // The editor is still open on the same playlist: the first row is the one
    // the keyboard moved up, which is only true if the session's copy survived.
    expect(
      find.byKey(const ValueKey('edit-0-/demo/amber.flac')),
      findsOneWidget,
      reason: 'the load that landed after the edit replaced the edited '
          'library with the one it started reading',
    );
    // A paused app advances no frames, so nothing could have moved while the
    // load landed; the app comes back before the sheet is asked to leave.
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
      await tester.pump();
    }
    await tester.tapAt(const Offset(210, 100));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('edit-search')),
      findsNothing,
      reason: 'a tap outside the editor closes it',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pl-pl-a')));
    await tester.pumpAndSettle();
    // The row the queue is playing is the playlist's first track: the queue is
    // built from the page's library, so this is the surface that says whether
    // the load replaced it.
    // The row, by key: its drawn name changes with the width it is given (the
    // row keeps the title whole and drops the artist when the pair does not
    // fit), and this assertion is about which track the cursor is on.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('queue-cursor')),
        matching: find.byKey(const ValueKey('queue-row-/demo/amber.flac')),
      ),
      findsOneWidget,
      reason: 'the load that landed after the edit replaced the page library '
          'with the one it started reading, and the queue plays the old order',
    );
  });

  testWidgets('an edit refused while the gate holds is written when it opens',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = library();
    // The same gate, held by hand: a load is in flight and the write is
    // refused rather than attempted. What matters is that the refusal leaves
    // the edit pending instead of counting it as written.
    final store = GxLibraryStore(() async => file)..hold('loading');
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          initialLibrary: lib,
          libraryStore: store,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tracks'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-0-/demo/blue_hour.mp3')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final moved = ['/demo/amber.flac', '/demo/blue_hour.mp3'];
    await waitFor(
      tester,
      () => _samePaths(lib.playlistById('pl-a')!.paths, moved),
      reason: 'the keyboard move to reach the playlist',
    );
    expect(
      await savedOrder(tester, send: AppLifecycleState.paused),
      isNull,
      reason: 'nothing may be written while the gate is shut',
    );

    // The gate opens, and the app is left again: the ordinary trigger the
    // person has anyway. Before this change the refusal had already cleared
    // the pending flag, so this second flush found nothing to write.
    final after = await tester.runAsync<List<String>?>(() async {
      store.release('loading');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!file.existsSync() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!file.existsSync()) return null;
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pls = (j['playlists'] as List).cast<Map<String, dynamic>>();
      return (pls.firstWhere((p) => p['id'] == 'pl-a')['paths'] as List)
          .cast<String>();
    });
    debugPrint('FLUSH after a refused write: on disk = $after');
    expect(
      after,
      moved,
      reason: 'the edit refused while the gate held was dropped: the flush '
          'after the gate opened had nothing left to write',
    );
  });

  test('a scan does not hold the library write gate', () async {
    final store = GxLibraryStore(() async => file);
    final lib = await store.load();
    final dir = Directory(p.join(tmp.path, 'music'))..createSync();
    for (final f in ['tagged.mp3', 'untagged_song.mp3', 'tagged.flac']) {
      File('test/fixtures/$f')
          .copySync(p.join(dir.path, f));
    }
    final scanning = lib.scan(dir);
    expect(
      store.open,
      isTrue,
      reason: 'a scan is not a load: the library can be written while it runs',
    );
    await scanning;
    expect(store.open, isTrue);
  });
  testWidgets('a scan names the files whose tags could not be read',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final music = Directory(p.join(tmp.path, 'music'))..createSync();
    final locked = File(p.join(music.path, 'locked.mp3'))
      ..writeAsBytesSync(File('test/fixtures/tagged.mp3').readAsBytesSync());
    File('test/fixtures/tagged.flac').copySync(p.join(music.path, 'Amber.flac'));
    // The precondition is a capability, not a platform: prove the file is
    // readable, take its mode away, then prove it is not. Where the machine
    // refuses to make it unreadable - NTFS has no mode bits, and a process with
    // root's rights ignores them anywhere - the test skips with that reason
    // rather than asserting a state this machine cannot produce. The skip shows
    // in the run's counts; it is never folded into a pass.
    expect(locked.readAsBytesSync(), isNotEmpty,
        reason: 'the file is readable before the mode changes');
    final chmod = Process.runSync('chmod', ['000', locked.path]);
    addTearDown(() => Process.runSync('chmod', ['644', locked.path]));
    var stillReadable = true;
    try {
      locked.readAsBytesSync();
    } catch (_) {
      stillReadable = false;
    }
    if (stillReadable) {
      markTestSkipped('chmod ${chmod.exitCode == 0 ? 'exited 0 but did not ' : 'could not '}'
          'make a file unreadable on this machine: NTFS has no mode bits, and '
          'rights above them ignore them, so the test cannot run here');
      return;
    }

    var asked = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          stateStore: StateStore(file: null),
          initialTracks: demoTracks(),
          initialLibrary: library(),
          libraryStore: GxLibraryStore(() async => file),
          pickFolder: () async {
            asked = true;
            return listedFolder(music);
          },
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text(tr('Scan a folder')).first);
      // Real time, real IO: the scan reads tags in an isolate.
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final scanned =
        find.textContaining('could not be read at all').evaluate().isNotEmpty;
    debugPrint('SCAN named the unreadable file: $scanned (picker asked: $asked)');
    expect(asked, isTrue, reason: 'the injected picker is the one that runs');
    expect(
      scanned,
      isTrue,
      reason: 'the scan says which file could not be read, not only how many',
    );
  });
}

/// A library load that takes as long as the test needs it to: a big library on
/// a slow disk. The gate is held for the whole of it, exactly as the real store
/// holds it.
class _SlowLoad extends GxLibraryStore {
  _SlowLoad(super.target, this.result);
  final GxLibrary result;
  final Completer<void> _gate = Completer<void>();
  void finish() => _gate.complete();

  @override
  Future<GxLibrary> load() async {
    hold('loading');
    try {
      await _gate.future;
      return result;
    } finally {
      release('loading');
    }
  }
}

class _RestoredQueue extends StateStore {
  _RestoredQueue(this.state) : super(file: null);
  final GxPlayerState state;

  @override
  Future<GxPlayerState> load() async => state;
}
