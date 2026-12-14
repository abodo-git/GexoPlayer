import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  late FakeBackend fake;
  late AudioEngine e;
  setUp(() {
    fake = FakeBackend();
    e = AudioEngine(backend: fake, onChanged: () {});
  });
  const good = 'test/fixtures/tagged.mp3';
  const good2 = 'test/fixtures/tagged.flac';

  test('gapless and prefetch are enabled on the backend', () {
    expect(fake.options['gapless-audio'], 'yes');
    expect(fake.options['prefetch-playlist'], 'yes');
  });


  test(
    'A-B loop: set A, set B, clear; B before A is ignored; new track clears',
    () async {
      await e.addTracks([GxTrack.fromPath(good), GxTrack.fromPath(good2)]);
      await e.cycleLoop(const Duration(seconds: 1));
      expect(e.loopA, const Duration(seconds: 1));
      expect(fake.loopA, isNull);
      await e.cycleLoop(const Duration(milliseconds: 500)); // before A: ignored
      expect(e.looping, isFalse);
      await e.cycleLoop(const Duration(seconds: 2));
      expect(e.looping, isTrue);
      expect(fake.loopA, const Duration(seconds: 1));
      expect(fake.loopB, const Duration(seconds: 2));
      await e.next();
      expect(e.looping, isFalse);
      expect(fake.loopA, isNull);
      await e.cycleLoop(const Duration(seconds: 1));
      await e.cycleLoop(const Duration(seconds: 2));
      await e.cycleLoop(Duration.zero); // third press clears
      expect(e.loopA, isNull);
      expect(fake.loopB, isNull);
    },
  );

  test('missing files are marked and skipped on advance', () async {
    await e.addTracks([
      GxTrack.fromPath(good),
      GxTrack.fromPath('test/fixtures/does_not_exist.mp3'),
      GxTrack.fromPath(good2),
    ]);
    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(fake.opened, good2);
    expect(e.playlist.tracks[1].missing, isTrue);
    expect(e.playlist.current!.path, good2);
  });

  test('previous skips missing files backwards', () async {
    await e.addTracks([
      GxTrack.fromPath(good),
      GxTrack.fromPath('test/fixtures/gone.mp3'),
      GxTrack.fromPath(good2),
    ]);
    await e.playIndex(2);
    await e.previous();
    expect(fake.opened, good);
  });

  test('all tracks missing stops instead of looping forever', () async {
    await e.addTracks([
      GxTrack.fromPath('nope1.mp3'),
      GxTrack.fromPath('nope2.mp3'),
    ]);
    expect(fake.isPlaying, isFalse);
    expect(e.playlist.tracks.every((t) => t.missing), isTrue);
  });

  test('a file that will not play stops and says so, and marks nothing',
      () async {
    await e.addTracks([GxTrack.fromPath(good), GxTrack.fromPath(good2)]);
    expect(fake.opened, good);
    fake.emitError('unsupported');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    // The file is there; the playback is not. The red strike means "this file
    // is gone", so it is not applied, and the queue is not consumed to hide
    // the failure.
    expect(e.playlist.tracks[0].missing, isFalse);
    expect(e.playlist.tracks[1].missing, isFalse);
    expect(fake.opened, good, reason: 'the player stops instead of skipping');
    expect(fake.isPlaying, isFalse);
    expect(e.playbackError, 'unsupported');
  });

  test('a file that is gone is still marked, and still skipped', () async {
    await e.addTracks([
      GxTrack.fromPath('nope-missing.mp3'),
      GxTrack.fromPath(good),
    ]);
    // The existsSync check is the only path that may claim a file is gone.
    expect(e.playlist.tracks[0].missing, isTrue);
    expect(fake.opened, good);
  });

  test('a backend that refuses the open is the same news as a stream error',
      () async {
    // The shipped backend can throw from open - a file mpv will not parse, a
    // device it cannot reach - and the fake could not do that until now, so the
    // engine's handling of it was never reached. Without the catch the throw
    // left _play: no mark, no skip, no sentence, and the queue left sitting on
    // a track that would never play.
    await e.addTracks([GxTrack.fromPath(good), GxTrack.fromPath(good2)]);
    fake.failOpen = StateError('mpv refused the file');
    // The press failed, and the caller is told: the engine does its bookkeeping
    // and still rejects, so the sentence on screen keeps coming from the place
    // that can show it.
    await expectLater(e.playIndex(1), throwsA(isA<StateError>()));
    expect(e.playbackError, contains('refused'),
        reason: 'the person is told, in the words the backend gave');
    expect(e.playlist.tracks[1].missing, isFalse,
        reason: 'a refusal is not the same news as a file that is gone');
    expect(fake.isPlaying, isFalse);
    expect(e.playlist.current?.path, good2,
        reason: 'the queue stays where the person put it');
  });

  test('the failure clears when a track does open', () async {
    await e.addTracks([GxTrack.fromPath(good), GxTrack.fromPath(good2)]);
    fake.emitError('unsupported');
    await Future<void>.delayed(Duration.zero);
    expect(e.playbackError, 'unsupported');
    await e.playIndex(1);
    expect(e.playbackError, isNull);
  });
}
