import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// The library a person actually has: files on disk that can stop being there
/// between one track and the next. No frame proves any of this, because it is
/// not what is drawn, it is what happens when the thing is used.
void main() {
  late Directory dir;
  late FakeBackend fake;
  late AudioEngine e;

  GxTrack f(String name) => GxTrack.fromPath(p.join(dir.path, name));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('gexo_vanished_');
    for (final n in ['a.mp3', 'b.mp3', 'c.mp3']) {
      File(p.join(dir.path, n)).writeAsBytesSync([0, 1, 2, 3]);
    }
    fake = FakeBackend();
    e = AudioEngine(backend: fake, onChanged: () {});
  });

  tearDown(() async {
    await deleteTestDir(dir);
  });

  test('one file gone: playback skips it and lands on the next one', () async {
    await e.addTracks([f('a.mp3'), f('b.mp3'), f('c.mp3')]);
    expect(fake.opened, p.join(dir.path, 'a.mp3'));

    File(p.join(dir.path, 'b.mp3')).deleteSync();
    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);

    expect(fake.opened, p.join(dir.path, 'c.mp3'), reason: 'skipped the gone file');
    expect(e.playlist.tracks[1].missing, isTrue, reason: 'b is marked');
    expect(e.playlist.tracks[2].missing, isFalse);
    expect(fake.isPlaying, isTrue);
  });

  test('the whole folder gone: it stops instead of spinning', () async {
    await e.addTracks([f('a.mp3'), f('b.mp3'), f('c.mp3')]);

    // The folder has to be gone for this test to mean anything. On Windows a
    // scanner can hold one of these files open for a moment after it is
    // written, and the delete then fails with a sharing violation (errno 32)
    // while nothing in this process holds it. So: retry, bounded.
    //
    // Narrow on purpose. Only a sharing violation on this delete retries and
    // only that one can skip; every other failure, and any failure after the
    // retries are spent, fails the test. A skip that also swallowed a
    // different fault would be a hole in the gate, and the skipped count is
    // the signal: this test skipping takes the run from 69 to 70, so a
    // recurring one shows up as a number rather than as silence.
    var gone = false;
    for (var attempt = 0; attempt < 12 && !gone; attempt++) {
      try {
        dir.deleteSync(recursive: true);
        gone = true;
      } on PathAccessException catch (e) {
        if (e.osError?.errorCode != 32) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    }
    if (!gone) {
      var survivors = 'nothing listable';
      try {
        survivors = dir
            .listSync(recursive: true)
            .map((f) => p.relative(f.path, from: dir.path))
            .join(', ');
      } catch (_) {
        // The listing is a courtesy; the skip below is the point.
      }
      // ignore: avoid_print
      print('VANISHED-FOLDER-SKIP: a sharing violation held the folder; '
          'still there: $survivors');
      markTestSkipped('the folder could not be deleted: a sharing violation '
          'held it, so the premise of this test could not be made true. '
          'Still there: $survivors');
      return;
    }

    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);

    // Every remaining track failed in a row, so the engine stops rather than
    // walking the queue forever.
    expect(fake.isPlaying, isFalse);
    // The two tracks it never opened are marked. The one that was already
    // playing keeps its state: a real backend holds the open handle, so it is
    // still playing a file that has left the disk. It gets marked the next
    // time the engine tries to open it, which is the only state it can know.
    expect(e.playlist.tracks[0].missing, isFalse, reason: 'was already open');
    expect(e.playlist.tracks[1].missing, isTrue);
    expect(e.playlist.tracks[2].missing, isTrue);
  });

  test('a gone file in the middle does not reorder the queue', () async {
    await e.addTracks([f('a.mp3'), f('b.mp3'), f('c.mp3')]);
    final order = e.playlist.tracks.map((t) => t.path).toList();
    File(p.join(dir.path, 'b.mp3')).deleteSync();
    fake.finishTrack();
    await Future<void>.delayed(Duration.zero);

    expect(e.playlist.tracks.map((t) => t.path).toList(), order);
  });
}
