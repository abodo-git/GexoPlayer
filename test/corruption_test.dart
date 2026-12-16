import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/m3u.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/track.dart';

import 'support/log_cleanup.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('gxcor'));
  tearDown(() => deleteTestDir(tmp));

  final garbage = {
    'empty': '',
    'truncated': '{"version":2,"tracks":["/a.mp3","/b',
    'not json': 'hello',
    'wrong type': '[1,2,3]',
    'nulls': 'null',
    'binary': String.fromCharCodes([0, 1, 2, 255, 254]),
  };

  for (final e in garbage.entries) {
    test('state store survives ${e.key}', () async {
      final f = File(p.join(tmp.path, 'state.json'))..writeAsStringSync(e.value);
      final s = await StateStore(file: f).load();
      expect(s.tracks, isEmpty);
      expect(s.volume, 0.8);
    });
    test('library store survives ${e.key}', () async {
      final f = File(p.join(tmp.path, 'lib.json'))..writeAsStringSync(e.value);
      final l = await GxLibraryStore(() async => f).load();
      expect(l.length, 0);
    });
    test('tag overrides survive ${e.key}', () async {
      final f = File(p.join(tmp.path, 'tags.json'))..writeAsStringSync(e.value);
      expect((await GxTagOverrides.load(f)).edits, isEmpty);
    });
  }

  test('state with wrong field types falls back per field', () {
    final s = GxPlayerState.fromJson({
      'tracks': 'nope',
      'index': 'x',
      'volume': 'loud',
      'speed': 99,
      'theme': 5,
      'eq': 'flat',
      'resume': [1],
      'lang': 3,
    });
    expect(s.tracks, isEmpty);
    expect(s.volume, 0.8);
    expect(s.speed, 2.0);
  });

  test('save is atomic: round trip leaves no temp file', () async {
    final f = File(p.join(tmp.path, 'sub', 'state.json'));
    final store = StateStore(file: f);
    final s = GxPlayerState()
      ..tracks = ['/a.mp3']
      ..volume = 0.3;
    await store.save(s);
    expect(File('${f.path}.tmp').existsSync(), isFalse);
    expect((await store.load()).volume, 0.3);
    // A stale temp file from a crash must not matter.
    File('${f.path}.tmp').writeAsStringSync('{broken');
    await store.save(s..volume = 0.5);
    expect((await store.load()).volume, 0.5);
  });

  group('m3u', () {
    test('BOM, CRLF, file:// and unicode paths', () {
      final text =
          '\uFEFF#EXTM3U\r\n#EXTINF:-1,x\r\n/music/أغنية جميلة.mp3\r\n'
          'file:///music/with%20space%23hash.mp3\r\n\r\nrelative/a b.flac\r\n';
      final out = GxM3u.decode(text, baseDir: '/base');
      // Compared on the separator-neutral form: a Windows build answers with
      // backslashes, which is what a Windows path looks like.
      String slashed(String p) => p.replaceAll(r'\', '/');
      expect(slashed(out[0]), '/music/أغنية جميلة.mp3');
      expect(slashed(out[1]), '/music/with space#hash.mp3');
      expect(slashed(out[2]), '/base/relative/a b.flac');
      expect(out.length, 3);
    });

    test('export then import keeps odd names', () {
      final tracks = [
        GxTrack('/m/100% #1 [live].mp3', 'a'),
        GxTrack('/m/ملف.mp3', 'ب'),
      ];
      expect(GxM3u.decode(GxM3u.encode(tracks)), tracks.map((t) => t.path));
    });
  });

  test('a library comes back as it was, read from the file it was saved to',
      () async {
    // The question is not "did the write return saved" but "is what came back
    // the same library". So the file is read and parsed here, by the same code
    // a restart would run, and every collection is compared with the original -
    // a field that toJson forgets is a field the person loses at the next
    // launch, with nothing said.
    final file = File(p.join(tmp.path, 'library.json'));
    final lib = GxLibrary();
    lib.roots.addAll(['/music', '/more music']);
    lib.entries['/music/one.mp3'] = GxEntry(
      '/music/one.mp3',
      'One',
      artist: 'The Artist',
      album: 'The Album',
      genre: 'Jazz',
      trackNumber: 3,
      year: 1999,
      durationMs: 245000,
      mtimeMs: 1700000000000,
      addedMs: 1700000001111,
    );
    lib.entries['/music/gone.mp3'] = GxEntry('/music/gone.mp3', 'Gone')
      ..missing = true;
    lib.favorites.addAll(['/music/one.mp3']);
    lib.recent.addAll(['/music/one.mp3', '/music/gone.mp3']);
    lib.plays['/music/one.mp3'] = 7;
    lib.lastPlayed['/music/one.mp3'] = 1700000002222;
    lib.addedAt['/music/gone.mp3'] = 1700000003333;
    lib.savePlaylist('Drive', ['/music/one.mp3', '/music/gone.mp3']);

    final store = GxLibraryStore(() async => file);
    expect(await store.save(lib), GxSaveResult.saved);
    expect(file.existsSync(), isTrue, reason: 'the write has to land first');

    final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final back = GxLibrary.fromJson(raw);

    // addedAt is compared apart: a load seeds it from each entry's own added
    // date, which is the documented answer for a file written before the map
    // existed. Everything else has to match exactly.
    final backJson = back.toJson()..remove('addedAt');
    final libJson = lib.toJson()..remove('addedAt');
    expect(backJson, libJson,
        reason: 'what the file gives back has to be what went in');
    expect(back.addedAt['/music/gone.mp3'], 1700000003333);
    expect(back.addedAt['/music/one.mp3'], 1700000001111,
        reason: 'seeded from the entry when the map did not carry it');
    expect(back.entries['/music/one.mp3']!.artist, 'The Artist');
    expect(back.entries['/music/one.mp3']!.trackNumber, 3);
    expect(back.entries['/music/one.mp3']!.durationMs, 245000);
    expect(back.entries['/music/one.mp3']!.addedMs, 1700000001111);
    expect(back.entries['/music/gone.mp3']!.missing, isTrue,
        reason: 'a struck row is a state the person made, not a cache');
    expect(back.plays['/music/one.mp3'], 7);
    expect(back.lastPlayed['/music/one.mp3'], 1700000002222);
    expect(back.favorites, lib.favorites);
    expect(back.recent, lib.recent, reason: 'recent is ordered, not a set');
    expect(back.playlists.single.name, 'Drive');
    expect(back.playlists.single.paths, lib.playlists.single.paths);
  });
}
