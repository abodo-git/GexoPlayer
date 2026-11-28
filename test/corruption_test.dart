import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/m3u.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('gxcor'));
  tearDown(() => tmp.deleteSync(recursive: true));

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
      final f = File('${tmp.path}/state.json')..writeAsStringSync(e.value);
      final s = await StateStore(file: f).load();
      expect(s.tracks, isEmpty);
      expect(s.volume, 0.8);
    });
    test('library store survives ${e.key}', () async {
      final f = File('${tmp.path}/lib.json')..writeAsStringSync(e.value);
      final l = await GxLibraryStore(() async => f).load();
      expect(l.length, 0);
    });
    test('tag overrides survive ${e.key}', () async {
      final f = File('${tmp.path}/tags.json')..writeAsStringSync(e.value);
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
    final f = File('${tmp.path}/sub/state.json');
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
      expect(out[0], '/music/أغنية جميلة.mp3');
      expect(out[1], '/music/with space#hash.mp3');
      expect(out[2], '/base/relative/a b.flac');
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
}
