import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';

import 'support/log_cleanup.dart';

// A folder that goes away (SD card out, drive unplugged, permission lost) and
// comes back. A listing that fails is not an empty listing: scan() must keep
// what it knows, say it could not read, and remove nothing. And the marks a
// person made (favourite, plays, recent, playlists, when a file was added)
// are path-keyed and must outlive even a genuine removal. Marking is only
// useful if it is reversible.
void main() {
  late Directory root;
  late Directory card;
  late Directory away;
  setUp(() {
    root = Directory.systemTemp.createTempSync('gxrescan');
    card = Directory(p.join(root.path, 'card'))..createSync();
    away = Directory(p.join(root.path, 'card_removed'));
    File('test/fixtures/tagged.mp3').copySync(p.join(card.path, 'Blue Hour.mp3'));
    File('test/fixtures/tagged.flac').copySync(p.join(card.path, 'Amber.flac'));
  });
  tearDown(() async {
    if (card.existsSync()) Process.runSync('chmod', ['755', card.path]);
    await deleteTestDir(root);
  });

  String keyOf(GxLibrary l, String part) =>
      l.entries.keys.firstWhere((k) => k.contains(part));

  test('a file whose tags cannot be read is named, and is not the same as a '
      'file with no tags', () async {
    final bare = File(p.join(card.path, 'bare.mp3'))
      ..writeAsBytesSync(File('test/fixtures/untagged_song.mp3').readAsBytesSync());
    final locked = File(p.join(card.path, 'locked.mp3'))
      ..writeAsBytesSync(File('test/fixtures/tagged.mp3').readAsBytesSync());
    // The precondition is a capability, not a platform: prove the file is
    // readable, take its mode away, then prove it is not. Where the machine
    // refuses to make it unreadable - NTFS has no mode bits, and a process with
    // root's rights ignores them anywhere - the test skips with that reason
    // rather than asserting a state this machine cannot produce. The skip shows
    // in the run's counts; it is never folded into a pass.
    expect(locked.readAsBytesSync(), isNotEmpty,
        reason: 'the file is readable before the mode changes');
    final chmod = Process.runSync('chmod', ['000', locked.path]);
    addTearDown(() => Process.runSync('chmod', ['644', locked.path]));
    var stillReadable = true;
    try {
      locked.readAsBytesSync();
    } catch (_) {
      stillReadable = false;
    }
    if (stillReadable) {
      markTestSkipped('chmod ${chmod.exitCode == 0 ? 'exited 0 but did not ' : 'could not '}'
          'make a file unreadable on this machine: NTFS has no mode bits, and '
          'rights above them ignore them, so the test cannot run here');
      return;
    }

    final lib = GxLibrary();
    final r = await lib.scan(card);
    debugPrint('RESCAN unreadable tags: ${r.unreadable} failed=${r.failed}');
    expect(r.unreadable, contains(locked.path));
    expect(
      r.unreadable,
      isNot(contains(bare.path)),
      reason: 'a file that carries no tags is a different answer',
    );
    // The row that cannot be read is rebuilt from what is known, so the screen
    // cannot keep showing tags it could not read.
    expect(lib.entries[locked.path]!.title, 'locked');
  });

  test('a scan says how many files the folder held, not only what changed',
      () async {
    final lib = GxLibrary();
    final first = await lib.scan(card);
    expect(first.found, 2, reason: 'two files were listed');
    // Nothing changed on the second pass, and the counts alone cannot say
    // whether that is because the folder is empty or because it is already in.
    final again = await lib.scan(card);
    expect(again.found, 2);
    expect(again.added + again.updated + again.removed, 0);

    final empty = Directory(p.join(root.path, 'empty'))..createSync();
    final nothing = await lib.scan(empty);
    expect(nothing.found, 0);
  });

  test('a scan of a folder that is there does not claim it went away',
      () async {
    final lib = GxLibrary();
    final r = await lib.scan(card);
    expect(r.rootGone, isFalse);
    expect(r.added, 2);
  });

  test('a scan given the listing still says the folder went away', () async {
    // The one folder source hands the scan its listing, so the scan no longer
    // walks the folder itself. What it must not lose is the answer about the
    // folder it names: rows taken by a vanished root have to say so, whoever
    // did the listing - "2 removed" on its own reads as something the person
    // did.
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    card.renameSync(away.path);
    final r = await lib.scan(card, listed: [blue, amber]);
    debugPrint('RESCAN listed away: error=${r.error} gone=${r.rootGone} '
        'removed=${r.removed}');
    expect(r.error, isNull);
    expect(r.rootGone, isTrue,
        reason: 'the folder it names is not there, and the summary says it');
    expect(r.removed, 2);
    expect(lib.length, 0);
  });

  test('a folder half read is indexed, and nothing is removed', () async {
    // One unreadable subfolder must not throw away the files beside it, and an
    // incomplete listing cannot say what is gone: index what was read, remove
    // nothing, and say which of the two happened.
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = p.join(card.path, 'Blue Hour.mp3');
    final r = await lib.scan(card,
        listed: [blue], listedError: 'Permission denied: ${p.join(card.path, 'sub')}');
    debugPrint('RESCAN half read: error=${r.error != null} found=${r.found} '
        'added=${r.added} removed=${r.removed} entries=${lib.length}');
    expect(r.found, 1, reason: 'the file that could be read is still a result');
    expect(r.error, isNotNull, reason: 'and the part that could not is said');
    expect(r.removed, 0, reason: 'an incomplete listing says nothing is gone');
    expect(lib.length, 2, reason: 'the rows that were not in the listing stay');
  });

  test('a scan indexes the listing it is given, not the disk', () async {
    // The listing is the answer to "what is in it". A scan that walked anyway
    // would be a second answer to a question already answered - and the one a
    // test could not fake.
    final lib = GxLibrary();
    final blue = p.join(card.path, 'Blue Hour.mp3');
    final r = await lib.scan(card, listed: [blue]);
    debugPrint('RESCAN listed one: found=${r.found} added=${r.added} '
        'keys=${lib.entries.keys.toList()}');
    expect(r.found, 1, reason: 'one file was listed, so one file was indexed');
    expect(r.added, 1);
    expect(lib.entries.keys, contains(blue));
    expect(lib.entries.keys.where((k) => k.endsWith('.flac')), isEmpty,
        reason: 'the disk holds an .flac too, and it was not in the listing');
  });

  test('a folder that does not exist: its rows go, the marks wait for it',
      () async {
    // Decision (Main, 2026-12-06): a missing root means the tracks are gone,
    // so its entries are removed rather than kept as rows that cannot play.
    // An ejected SD card lands here. Nothing is lost: favourites, plays,
    // recent, playlist rows and addedAt are path-keyed and survive removal,
    // and everything comes back on the next successful scan.
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final amber = keyOf(lib, 'Amber');
    lib.toggleFavorite(blue);
    lib.played(blue);
    lib.played(blue);
    lib.played(amber);
    final pl = lib.savePlaylist('Drive', [blue, amber])!;
    final added = lib.entries[blue]!.addedMs;
    final plays = lib.plays[blue];

    card.renameSync(away.path);
    final r = await lib.scan(card);
    debugPrint('RESCAN away: error=${r.error} removed=${r.removed} '
        'entries=${lib.length}');
    expect(r.error, isNull);
    expect(r.removed, 2);
    expect(
      r.rootGone,
      isTrue,
      reason: 'the summary has to say the folder went away, not only how many '
          'rows it took with it',
    );
    expect(lib.entries, isEmpty, reason: 'no rows that cannot play');
    expect(lib.favorites, contains(blue));
    expect(lib.plays[blue], plays);
    expect(lib.recent, containsAll([blue, amber]));
    final p = lib.playlistById(pl.id)!;
    expect(p.paths, [blue, amber]);
    expect(lib.missingIn(p), [blue, amber]);
    expect(lib.favoriteEntries(), isEmpty, reason: 'no phantom rows');

    away.renameSync(card.path);
    final back = await lib.scan(card);
    expect(back.added, 2);
    expect(lib.entries[blue]!.addedMs, added, reason: 'added date kept');
    expect(lib.favoriteEntries().map((e) => e.path), [blue]);
    expect(lib.plays[blue], plays);
    expect(lib.missingIn(lib.playlistById(pl.id)!), isEmpty);
  });

  test('an unreadable root removes nothing and reports the error', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    Process.runSync('chmod', ['000', card.path]);
    var readable = true;
    try {
      card.listSync();
    } catch (_) {
      readable = false;
    }
    if (readable) {
      markTestSkipped('running with rights that ignore chmod 000');
      return;
    }
    final r = await lib.scan(card);
    debugPrint('RESCAN unreadable: error=${r.error != null} '
        'removed=${r.removed} entries=${lib.length}');
    expect(r.error, isNotNull);
    expect(r.removed, 0);
    expect(lib.length, 2);
  });

  test('a genuinely removed file keeps its marks and its added date',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    lib.toggleFavorite(blue);
    lib.played(blue);
    final added = lib.entries[blue]!.addedMs;
    final plays = lib.plays[blue];
    final file = File(blue);
    final saved = file.readAsBytesSync();

    file.deleteSync();
    final gone = await lib.scan(card);
    expect(gone.error, isNull);
    expect(gone.removed, 1, reason: 'a successful listing without it');
    expect(lib.entries[blue], isNull);
    expect(lib.favorites, contains(blue));
    expect(lib.plays[blue], plays);
    expect(lib.favoriteEntries(), isEmpty, reason: 'no phantom row');

    await Future<void>.delayed(const Duration(milliseconds: 20));
    file.writeAsBytesSync(saved);
    final back = await lib.scan(card);
    debugPrint('RESCAN back: added=${back.added} addedMs same='
        '${lib.entries[blue]!.addedMs == added}');
    expect(back.added, 1);
    expect(lib.entries[blue]!.addedMs, added,
        reason: 'keeps its place in Recently added');
    expect(lib.favoriteEntries().map((e) => e.path), [blue]);
    expect(lib.plays[blue], plays);
  });

  test('the added date also survives a save and load', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final added = lib.entries[blue]!.addedMs;
    final file = File(blue);
    final saved = file.readAsBytesSync();
    file.deleteSync();
    await lib.scan(card);
    final reloaded = GxLibrary.fromJson(lib.toJson());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    file.writeAsBytesSync(saved);
    await reloaded.scan(card);
    expect(reloaded.entries[blue]!.addedMs, added);
  });

  test('a library saved before addedAt existed seeds it from the entries',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = keyOf(lib, 'Blue Hour');
    final j = lib.toJson()..remove('addedAt');
    final old = GxLibrary.fromJson(j);
    expect(old.addedAt[blue], lib.entries[blue]!.addedMs);
  });
}
