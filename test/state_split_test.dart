import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';

import 'support/log_cleanup.dart';

/// The state file on his machine right now was written by the old code, with
/// the queue inside it. Splitting the queue out has to read that file, keep
/// his queue and his position, and survive being interrupted.
void main() {
  late Directory dir;
  late File stateFile;
  late File queueFile;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('gxsplit');
    stateFile = File(p.join(dir.path, StateStore.fileName));
    queueFile = File(p.join(dir.path, StateStore.queueFileName));
  });

  tearDown(() async {
    await deleteTestDir(dir);
  });

  /// An old-format file, written by the code that writes it today: the same
  /// toJson the old version used, not a hand-built map that matches what this
  /// test thinks the format is.
  GxPlayerState writeOldFormat({int tracks = 3000, int index = 1234}) {
    final s = GxPlayerState()
      ..tracks = [for (var i = 0; i < tracks; i++) '/music/track$i.mp3']
      ..index = index
      ..positionMs = 123456
      ..volume = 0.42
      ..shuffle = true;
    stateFile.writeAsStringSync(jsonEncode(s.toJson()));
    return s;
  }

  test('an old file migrates: queue, index and position all survive', () async {
    writeOldFormat();
    final before = stateFile.lengthSync();
    final store = StateStore(file: stateFile);
    final s = await store.load();

    expect(store.loadError, isNull);
    expect(store.asidePath, isNull, reason: 'the old file must not be set aside');
    expect(s.tracks, hasLength(3000));
    expect(s.tracks.first, '/music/track0.mp3');
    expect(s.tracks.last, '/music/track2999.mp3');
    expect(s.index, 1234);
    expect(s.positionMs, 123456);
    expect(s.volume, closeTo(0.42, 1e-9));
    expect(s.shuffle, isTrue);

    // The split happened: the queue is in its own file, the state file shrank.
    expect(queueFile.existsSync(), isTrue);
    final queue = jsonDecode(queueFile.readAsStringSync()) as List;
    expect(queue, hasLength(3000));
    final stateJson = jsonDecode(stateFile.readAsStringSync()) as Map;
    expect(stateJson.containsKey('tracks'), isFalse);
    expect(stateFile.lengthSync(), lessThan(before ~/ 10));
    expect(stateFile.lengthSync(), lessThan(2000));
  });

  test('a track advance writes the small file and not the queue', () async {
    writeOldFormat();
    final store = StateStore(file: stateFile);
    final s = await store.load();
    final queueBefore = queueFile.readAsBytesSync();
    store.bytesWritten = 0;
    store.stateWrites = 0;
    store.queueWrites = 0;

    // Press next fifty times: index and position change, the queue does not.
    for (var i = 0; i < 50; i++) {
      s.index = 1300 + i;
      s.positionMs = i * 1000;
      await store.save(s);
    }

    expect(store.queueWrites, 0, reason: 'the queue file was rewritten');
    expect(store.stateWrites, 50);
    expect(queueFile.readAsBytesSync(), queueBefore,
        reason: 'the queue file changed on a track advance');
    expect(
      store.bytesWritten,
      lessThan(50 * 2000),
      reason: 'fifty advances wrote ${store.bytesWritten} bytes',
    );
    // And what was written is enough to come back to the same place.
    final again = await StateStore(file: stateFile).load();
    expect(again.tracks, hasLength(3000));
    expect(again.index, 1349);
    expect(again.positionMs, 49000);
  });

  test('a genuine queue change writes the queue file once', () async {
    writeOldFormat(tracks: 3000);
    final store = StateStore(file: stateFile);
    final s = await store.load();
    store.bytesWritten = 0;
    store.queueWrites = 0;

    s.tracks = [...s.tracks.sublist(0, 2999)];
    await store.save(s);

    expect(store.queueWrites, 1);
    final queue = jsonDecode(queueFile.readAsStringSync()) as List;
    expect(queue, hasLength(2999));
    expect(
      store.bytesWritten,
      greaterThan(50000),
      reason: 'a real queue change should cost the queue, and it did not',
    );
  });

  group('an interrupted migration', () {
    test('after the queue write and before the state rewrite', () async {
      // Exactly what the disk holds if the process died between the two
      // writes: the old file, whole, plus the new queue file.
      writeOldFormat();
      final old = stateFile.readAsStringSync();
      queueFile.writeAsStringSync(
        jsonEncode([for (var i = 0; i < 3000; i++) '/music/track$i.mp3']),
      );
      expect(stateFile.readAsStringSync(), old);

      final store = StateStore(file: stateFile);
      final s = await store.load();
      expect(s.tracks, hasLength(3000));
      expect(s.index, 1234);
      expect(store.loadError, isNull);
      // The next load finishes the job.
      final stateJson = jsonDecode(stateFile.readAsStringSync()) as Map;
      expect(stateJson.containsKey('tracks'), isFalse);
    });

    test('with the queue file damaged, the old file still has the queue',
        () async {
      writeOldFormat();
      queueFile.writeAsStringSync('{ this is not a queue');
      final store = StateStore(file: stateFile);
      final s = await store.load();
      expect(s.tracks, hasLength(3000),
          reason: 'a damaged queue file lost the queue the old file still had');
      expect(s.index, 1234);
      // It repairs itself: the queue file is rewritten from the old copy.
      final queue = jsonDecode(queueFile.readAsStringSync()) as List;
      expect(queue, hasLength(3000));
    });

    test('with the queue damaged after the split, the loss is reported',
        () async {
      // The state file no longer has the queue, and the queue file is gone
      // bad: an empty player is all that can be shown, but it must say so
      // rather than look like a fresh install.
      writeOldFormat();
      final store = StateStore(file: stateFile);
      await store.load();
      queueFile.writeAsStringSync('not json at all');
      final again = StateStore(file: stateFile);
      final s = await again.load();
      expect(s.tracks, isEmpty);
      expect(again.loadError, isNotNull,
          reason: 'a lost queue looked like a fresh install');
    });
  });

  group('the guards can fail', () {
    test('the queue counter sees a real queue change, not an equal copy',
        () async {
      writeOldFormat(tracks: 100);
      final store = StateStore(file: stateFile);
      final s = await store.load();
      store.queueWrites = 0;

      // Same contents, new list object: not a queue change.
      s.tracks = List<String>.of(s.tracks);
      await store.save(s);
      expect(store.queueWrites, 0);

      // One entry different: a queue change, and the counter has to say so.
      s.tracks[7] = '/music/other.mp3';
      await store.save(s);
      expect(store.queueWrites, 1,
          reason: 'the counter missed a genuine queue change');
    });

    test('a state file that still carries a queue is always rewritten',
        () async {
      // The interrupted migration can also be met from the other side: the
      // queue file is right, and the state file was left in the old shape.
      writeOldFormat(tracks: 200);
      final store = StateStore(file: stateFile);
      await store.load();
      // Put the queue back into the state file by hand, as a crash before the
      // rewrite would have left it.
      final raw = jsonDecode(stateFile.readAsStringSync()) as Map;
      raw['tracks'] = [for (var i = 0; i < 200; i++) '/music/track$i.mp3'];
      stateFile.writeAsStringSync(jsonEncode(raw));

      final again = StateStore(file: stateFile);
      final s = await again.load();
      expect(s.tracks, hasLength(200));
      final after = jsonDecode(stateFile.readAsStringSync()) as Map;
      expect(after.containsKey('tracks'), isFalse,
          reason: 'the old-format state file was left in the old shape');
    });

    test('the advance measurement is large enough to tell the two apart',
        () async {
      writeOldFormat(tracks: 3000);
      final store = StateStore(file: stateFile);
      final s = await store.load();
      final whole = jsonEncode(s.toJson()).length;
      final small = stateFile.lengthSync();
      expect(whole, greaterThan(small * 50),
          reason: 'the old write ($whole B) and the new one ($small B) are too '
              'close for this measurement to mean anything');
    });
  });

  group('a queue write that is killed or fails', () {
    test('a truncated temp file from a killed write does not touch the queue',
        () async {
      // writeAtomic writes gexoplayer_queue.json.tmp and renames it over the
      // queue. A kill during the temp write leaves exactly this: a partial
      // temp file, and the queue as it was.
      writeOldFormat(tracks: 500);
      await StateStore(file: stateFile).load();
      final queueBefore = queueFile.readAsBytesSync();
      File('${queueFile.path}.tmp').writeAsStringSync('["/music/track0.mp3", "/mus');

      final store = StateStore(file: stateFile);
      final s = await store.load();
      expect(s.tracks, hasLength(500),
          reason: 'a half-written temp file was read as the queue');
      expect(store.loadError, isNull);
      expect(queueFile.readAsBytesSync(), queueBefore);
    });

    test('a queue write that fails leaves the queue and the state alone',
        () async {
      // The rename cannot happen when the temp path is a directory. The queue
      // file must be byte-identical afterwards, and the state file must not be
      // written either: it would then describe a queue that was never saved.
      writeOldFormat(tracks: 400);
      final store = StateStore(file: stateFile);
      final s = await store.load();
      final queueBefore = queueFile.readAsBytesSync();
      final stateBefore = stateFile.readAsBytesSync();
      Directory('${queueFile.path}.tmp').createSync();

      s.tracks = [...s.tracks.sublist(0, 399)];
      store.queueWrites = 0;
      store.stateWrites = 0;
      await store.save(s);

      expect(store.queueWrites, 0, reason: 'the write reported success');
      expect(store.stateWrites, 0,
          reason: 'the state was written after the queue write failed');
      expect(queueFile.readAsBytesSync(), queueBefore);
      expect(stateFile.readAsBytesSync(), stateBefore);
    });
  });
}
