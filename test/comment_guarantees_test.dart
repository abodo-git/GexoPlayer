// Three promises that until now lived only in a comment.
//
// A comment that describes a rule nobody enforces teaches the next reader that
// comments are where rules go to rest. These are the three in lib/ whose
// breaking would be silent: the audio file is never modified by a tag edit, the
// library store never throws, and a cover is read at most once per path. Each
// gets the check a future change would trip.
//
// What this does not cover: the rest of the promise-shaped comments in lib/.
// Most are decoration and should be deleted rather than tested; the ones here
// are the ones a change could break with nothing going red.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/cover_cache.dart';

import 'support/log_cleanup.dart';

void main() {
  group('a tag edit', () {
    test('never touches the audio file', () async {
      final dir = Directory.systemTemp.createTempSync('gxtagpromise');
      addTearDown(() => deleteTestDir(dir));
      // Bytes that are not valid audio: the point is that they survive.
      final audio = File(p.join(dir.path, 'a.mp3'))..writeAsBytesSync([1, 2, 3, 4, 5]);
      final before = audio.readAsBytesSync();
      final beforeStamp = audio.lastModifiedSync();

      final o = GxTagOverrides()
        ..set(audio.path, const GxTagEdit(title: 'Renamed', artist: 'Someone'));
      o.applyTo(GxTrack(audio.path, 'Original'));
      // Saving the overrides goes to the tags file, never to the audio.
      final tags = File(p.join(dir.path, 'tags.json'));
      expect(await o.save(tags), isNull, reason: 'the tags file is writable');

      expect(audio.readAsBytesSync(), before,
          reason: 'the audio file is never modified by a tag edit');
      expect(audio.lastModifiedSync(), beforeStamp);
      expect(tags.existsSync(), isTrue, reason: 'the override went somewhere');
    });
  });

  group('the library store', () {
    test('does not throw when the file cannot be read', () async {
      // The target itself failing is the path that reaches the outer catch: a
      // directory in the file's place never gets there, because exists() is
      // false for a directory and the store returns an empty library before it
      // ever reads. That version of this test passed with the promise broken.
      final store = GxLibraryStore(() async => throw StateError('no path'));
      late GxLibrary lib;
      await expectLater(
        store.load().then((v) => lib = v),
        completes,
        reason: 'a library that cannot be read is empty, not an exception',
      );
      expect(lib.entries, isEmpty);
    });

    test('does not throw when the file cannot be written', () async {
      final dir = Directory.systemTemp.createTempSync('gxlibpromise2');
      addTearDown(() => deleteTestDir(dir));
      final blocked = Directory(p.join(dir.path, 'library.json'))..createSync();
      final store = GxLibraryStore(() async => File(blocked.path));
      final lib = GxLibrary()..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'A');
      expect(await store.save(lib), GxSaveResult.failed,
          reason: 'a write that cannot land is reported, not thrown');
    });
  });

  group('the cover cache', () {
    test('reads a path at most once, even for concurrent asks', () async {
      var reads = 0;
      final cache = GxCoverCache(loader: (path) async {
        reads++;
        return Uint8List.fromList([9]);
      });
      final asks = await Future.wait([
        for (var i = 0; i < 5; i++) cache.read('/music/a.mp3'),
      ]);
      expect(reads, 1, reason: 'five rows asking at once are one read');
      expect(asks.every((b) => b != null), isTrue);
      await cache.read('/music/a.mp3');
      expect(reads, 1, reason: 'a known path is served from the cache');
      expect(cache.knows('/music/a.mp3'), isTrue);
    });

    test('remembers a missing cover as missing', () async {
      var reads = 0;
      final cache = GxCoverCache(loader: (path) async {
        reads++;
        return null;
      });
      expect(await cache.read('/music/none.mp3'), isNull);
      expect(cache.knows('/music/none.mp3'), isTrue,
          reason: 'missing is a result, not an absence');
      expect(await cache.read('/music/none.mp3'), isNull);
      expect(reads, 1, reason: 'a file with no cover is not re-read every frame');
    });
  });
}
