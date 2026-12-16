import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/track.dart';

import 'support/log_cleanup.dart';

/// Where the "cannot play" number comes from, and when it changes.
///
/// It used to come from stat-ing every file in the playlist on every render: a
/// measurement of the machine taken while drawing a row, which stalls on a real
/// library and answers a different question - the disk right now, not the
/// library. It comes from the index now, the same flag the queue and the
/// up-next sheet draw, so the three surfaces agree by construction.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('gexo-miss-');
  });
  tearDown(() async {
    await deleteTestDir(tmp);
  });

  File file(String name, {bool create = true}) {
    final f = File(p.join(tmp.path, name));
    if (create && !f.existsSync()) f.writeAsStringSync('not really audio');
    return f;
  }

  test('the count comes from the index, not from the disk', () {
    final lib = GxLibrary();
    final onDisk = file('here.mp3');
    expect(onDisk.existsSync(), isTrue);
    // The proof that no stat happens: this file is right there, and the
    // library still does not have it, so it cannot play from here.
    final p = lib.createPlaylist('Mix', paths: [onDisk.path, '/idx/a.mp3'])!;
    expect(lib.missingIn(p), [onDisk.path, '/idx/a.mp3']);

    lib.entries['/idx/a.mp3'] = GxEntry('/idx/a.mp3', 'A');
    expect(
      lib.missingIn(p),
      [onDisk.path],
      reason: 'an indexed row that is not flagged is present',
    );

    lib.noteMissing('/idx/a.mp3');
    expect(lib.missingIn(p), unorderedEquals([onDisk.path, '/idx/a.mp3']));

    lib.noteMissing('/idx/a.mp3', missing: false);
    expect(lib.missingIn(p), [onDisk.path]);
  });

  test('a file that comes back while the app is open clears its mark', () async {
    final f = file('back.mp3');
    final lib = GxLibrary();
    await lib.scan(tmp);
    final pl = lib.savePlaylist('Drive', [f.path])!;
    expect(lib.missingIn(pl), isEmpty);

    // Gone, without a scan: the engine is what notices.
    f.deleteSync();
    final fake = FakeBackend();
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: true,
    );
    engine.playlist.add([GxTrack(f.path, 'Back'), GxTrack('/x/next.mp3', 'N')]);
    await engine.playIndex(0);
    // No backend error needed: the engine checks the file before handing it to
    // the backend, which is what the shipped build does. That check used to
    // skip silently, so the notice never appeared where people actually run it.
    expect(engine.lastSkipped?.path, f.path);
    expect(engine.playlist.tracks.first.missing, isTrue);

    // The library hears the same fact, without a rescan.
    lib.noteMissing(f.path);
    expect(lib.missingIn(lib.playlistById(pl.id)!), [f.path]);

    // It comes back while the app is open. Nothing is restarted.
    f.writeAsStringSync('audio again');
    await engine.playIndex(0);
    expect(
      engine.playlist.tracks.first.missing,
      isFalse,
      reason: 'a file that is there is not missing',
    );
    lib.noteMissing(f.path, missing: false);
    expect(lib.missingIn(lib.playlistById(pl.id)!), isEmpty);
  });

  test('a scan never removes a playlist row', () async {
    final f = file('vanish.mp3');
    final lib = GxLibrary();
    await lib.scan(tmp);
    final pl = lib.savePlaylist('Keep me', [f.path])!;

    f.deleteSync();
    final r = await lib.scan(tmp);
    expect(r.error, isNull);
    expect(lib.entries, isEmpty, reason: 'the index drops what is gone');
    final after = lib.playlistById(pl.id)!;
    expect(
      after.paths,
      [f.path],
      reason: 'the row stays: only "Remove missing" forgets it',
    );
    expect(lib.missingIn(after), [f.path]);

    // And the way back: the file returns, the scan re-indexes it, the row
    // plays again. No row was ever removed.
    f.writeAsStringSync('back');
    await lib.scan(tmp);
    expect(lib.missingIn(lib.playlistById(pl.id)!), isEmpty);
    expect(lib.playlistById(pl.id)!.paths, [f.path]);
  });

  test('the flag survives a save and a load', () {
    final lib = GxLibrary();
    lib.entries['/a.mp3'] = GxEntry('/a.mp3', 'A');
    lib.entries['/b.mp3'] = GxEntry('/b.mp3', 'B');
    lib.noteMissing('/b.mp3');
    final back = GxLibrary.fromJson(lib.toJson());
    expect(back.entries['/a.mp3']!.missing, isFalse);
    expect(back.entries['/b.mp3']!.missing, isTrue);
  });
}
