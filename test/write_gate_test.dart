import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';

import 'support/log_cleanup.dart';

// The rule "never write while the state is not the saved state yet" lives in
// the store's write entry point, so every caller inherits it. These tests call
// save() directly: no UI, no debounce, no lifecycle, which is the point.
// Plain test(), not testWidgets: real file IO never runs under the fake clock.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('gxgate'));
  tearDown(() => deleteTestDir(tmp));

  Map<String, dynamic> read(File f) =>
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;

  test('library: a save while the load is in flight is refused', () async {
    final file = File(p.join(tmp.path, 'lib.json'));
    final good = GxLibrary()..favorites.add('/a.mp3');
    final store = GxLibraryStore(() async => file);
    await store.save(good);
    expect(store.open, isTrue);

    final loading = store.load(); // not awaited: the load is in flight
    expect(store.holds, {'loading'});
    await store.save(GxLibrary()); // an empty library must not land
    final loaded = await loading;
    expect(read(file)['favorites'], ['/a.mp3'], reason: 'file untouched');
    expect(loaded.favorites, {'/a.mp3'});
    expect(store.open, isTrue, reason: 'released when the load ends');

    await store.save(GxLibrary()..favorites.add('/b.mp3'));
    expect(read(file)['favorites'], ['/b.mp3'], reason: 'open gate writes');
  });

  test('library: a failed load still releases the gate', () async {
    final file = File(p.join(tmp.path, 'lib.json'))..writeAsStringSync('{not json');
    final store = GxLibraryStore(() async => file);
    await store.load();
    expect(store.open, isTrue);
  });

  test('state: restoring holds the gate until released', () async {
    final file = File(p.join(tmp.path, 'state.json'));
    final store = StateStore(file: file);
    await store.save(GxPlayerState()..positionMs = 4242);
    store.hold('restoring');
    await store.save(GxPlayerState()); // a default snapshot must not land
    expect(read(file)['positionMs'], 4242, reason: 'file untouched');
    store.release('restoring');
    await store.save(GxPlayerState()..positionMs = 7);
    expect(read(file)['positionMs'], 7);
  });

  test('state: two holds need two releases', () async {
    final store = StateStore(file: File(p.join(tmp.path, 's.json')));
    store.hold('loading');
    store.hold('restoring');
    store.release('loading');
    expect(store.open, isFalse);
    expect(store.holds, {'restoring'});
    store.release('restoring');
    expect(store.open, isTrue);
  });

  test('library: an unreadable file is moved aside, not overwritten', () async {
    final file = File(p.join(tmp.path, 'lib.json'))
      ..writeAsStringSync('{"favorites": ["/precious.mp3"], broken');
    final store = GxLibraryStore(() async => file);
    final lib = await store.load();
    expect(lib.entries, isEmpty);
    expect(store.loadError, isNotNull, reason: 'the failure is reported');
    final aside = store.asidePath;
    expect(aside, isNotNull);
    expect(File(aside!).readAsStringSync(), contains('/precious.mp3'),
        reason: 'the original bytes are kept');
    expect(file.existsSync(), isFalse, reason: 'nothing left to overwrite');
    await store.save(GxLibrary()..favorites.add('/new.mp3'));
    expect(read(file)['favorites'], ['/new.mp3']);
    expect(File(aside).readAsStringSync(), contains('/precious.mp3'),
        reason: 'still there after the next save');
  });

  test('library: a good file reports no error', () async {
    final file = File(p.join(tmp.path, 'lib.json'));
    final store = GxLibraryStore(() async => file);
    await store.save(GxLibrary()..favorites.add('/a.mp3'));
    await store.load();
    expect(store.loadError, isNull);
    expect(store.asidePath, isNull);
  });

  test('state: an unreadable file is moved aside too', () async {
    final file = File(p.join(tmp.path, 'state.json'))..writeAsStringSync('nope');
    final store = StateStore(file: file);
    await store.load();
    expect(store.loadError, isNotNull);
    expect(File(store.asidePath!).readAsStringSync(), 'nope');
    expect(file.existsSync(), isFalse);
  });

  test('asides are capped: only the newest three are kept', () async {
    final file = File(p.join(tmp.path, 'lib.json'));
    final store = GxLibraryStore(() async => file);
    final kept = <String>[];
    for (var n = 0; n < 5; n++) {
      file.writeAsStringSync('broken $n');
      await store.load();
      kept.add(store.asidePath!);
      await Future<void>.delayed(const Duration(milliseconds: 3));
    }
    final left = tmp
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.corrupt-'))
        .map((f) => f.readAsStringSync())
        .toList()
      ..sort();
    expect(left, ['broken 2', 'broken 3', 'broken 4'],
        reason: 'newest three survive, oldest two pruned');
  });
}
