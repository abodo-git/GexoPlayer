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
    dir.deleteSync(recursive: true);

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
