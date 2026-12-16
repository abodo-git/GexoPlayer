import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

// A playlist edit is only real if it survives the file. The widget tests prove
// the sheet changes the object in memory; these prove the object comes back
// the same way after a save and a load, which is what he sees after a restart.
// Plain test(), not testWidgets: real file IO never finishes under the fake
// clock.
void main() {
  late Directory tmp;
  late File file;
  late Directory card;
  late Directory away;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('gxplist');
    file = File(p.join(tmp.path, 'library.json'));
    card = Directory(p.join(tmp.path, 'card'))..createSync();
    away = Directory(p.join(tmp.path, 'card_removed'));
    File('test/fixtures/tagged.mp3').copySync(p.join(card.path, 'Blue Hour.mp3'));
    File('test/fixtures/tagged.flac').copySync(p.join(card.path, 'Amber.flac'));
    File('test/fixtures/tagged.mp3').copySync(p.join(card.path, 'Night Drive.mp3'));
  });
  tearDown(() => deleteTestDir(tmp));

  Future<GxLibrary> reopen(GxLibrary l) async {
    final store = GxLibraryStore(() async => file);
    await store.save(l);
    return GxLibraryStore(() async => file).load();
  }

  String keyOf(GxLibrary l, String part) =>
      l.entries.keys.firstWhere((k) => k.contains(part));

  test('a reorder comes back in the new order, with the same id', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    final night = keyOf(lib, 'Night Drive');
    final p = lib.createPlaylist('Drive', paths: [blue, amber, night])!;

    // What the editor writes when a row is dragged to the top.
    lib.setPlaylistTracks(p.id, [night, blue, amber]);
    final back = await reopen(lib);

    final again = back.playlistById(p.id)!;
    expect(again.paths, [night, blue, amber]);
    expect(again.name, 'Drive');
    debugPrint('PLIST reorder kept: ${again.paths.length} rows, id ${again.id}');
  });

  test('a removal comes back removed', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    final p = lib.createPlaylist('Drive', paths: [blue, amber])!;

    lib.setPlaylistTracks(p.id, [amber]);
    final back = await reopen(lib);
    expect(back.playlistById(p.id)!.paths, [amber]);
  });

  test('a rename comes back under the new name, still the same playlist',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final p = lib.createPlaylist('Drive', paths: [blue])!;
    expect(lib.renamePlaylist(p.id, 'Late drive'), isTrue);

    final back = await reopen(lib);
    final again = back.playlistById(p.id);
    expect(again, isNotNull, reason: 'identity survives the rename');
    expect(again!.name, 'Late drive');
    expect(again.paths, [blue]);
    expect(back.playlistNamed('Late drive'), isNotNull);
    expect(back.playlistNamed('Drive'), isNull);
  });

  test('a delete stays deleted, and an undo restores it whole', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    final p = lib.createPlaylist('Drive', paths: [blue, amber])!;

    expect(lib.deletePlaylist(p.id), isTrue);
    var back = await reopen(lib);
    expect(back.playlistById(p.id), isNull, reason: 'gone after a reload');

    // The snackbar's undo, then another restart.
    lib.restorePlaylist(p);
    back = await reopen(lib);
    expect(back.playlistById(p.id)!.paths, [blue, amber],
        reason: 'undo survives the restart too');
  });

  test('a folder that leaves and returns keeps the playlist rows across saves',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    final p = lib.createPlaylist('Drive', paths: [blue, amber])!;

    card.renameSync(away.path);
    final gone = await lib.scan(card);
    expect(gone.removed, 3, reason: 'the three files under the card');

    // Saved and loaded while the card is out: the rows are still named.
    var back = await reopen(lib);
    expect(back.playlistById(p.id)!.paths, [blue, amber]);
    expect(back.favoriteEntries(), isEmpty);

    away.renameSync(card.path);
    await back.scan(card);
    expect(back.missingIn(back.playlistById(p.id)!), isEmpty,
        reason: 'the rows resolve again once the files are back');
    expect(back.playlistById(p.id)!.paths, [blue, amber],
        reason: 'and in the same order');
  });

  test('saving twice does not duplicate playlists or lose their order',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    final p = lib.createPlaylist('Drive', paths: [blue, amber])!;
    final q = lib.createPlaylist('Gym', paths: [amber])!;

    var back = await reopen(lib);
    back = await reopen(back);
    expect(back.playlists, hasLength(2));
    expect(back.playlistById(p.id)!.paths, [blue, amber]);
    expect(back.playlistById(q.id)!.paths, [amber]);
  });
}
