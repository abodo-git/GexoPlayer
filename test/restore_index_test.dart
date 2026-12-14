// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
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
  const a = '/library/Blue Hour.mp3';
  const b = '/library/Amber.flac';

  GxLibrary indexed() => GxLibrary()
    ..entries[a] = GxEntry(a, 'Blue Hour', durationMs: 180000)
    ..entries[b] = GxEntry(b, 'Amber', durationMs: 240000);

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
    final gone = e.markMissingFiles(exists: (p) => p != gonePath);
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
    final gone = e.markMissingFiles(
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
  });
}
