import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';

// A folder that goes away (SD card out, drive unplugged) and comes back.
// scan() drops the entries of vanished files, so the marks a person made on
// them (favourite, plays, recent, playlist rows) must live on, and be there
// again when the folder returns. Marking is only useful if it is reversible.
void main() {
  late Directory root;
  late Directory card;
  late Directory away;
  setUp(() {
    root = Directory.systemTemp.createTempSync('gxrescan');
    card = Directory('${root.path}/card')..createSync();
    away = Directory('${root.path}/card_removed');
    File('test/fixtures/tagged.mp3').copySync('${card.path}/Blue Hour.mp3');
    File('test/fixtures/tagged.flac').copySync('${card.path}/Amber.flac');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('marks survive a folder that goes away and comes back', () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = lib.entries.keys.firstWhere((k) => k.contains('Blue Hour'));
    final amber = lib.entries.keys.firstWhere((k) => k.contains('Amber'));
    final addedBefore = lib.entries[blue]!.addedMs;
    lib.toggleFavorite(blue);
    lib.played(blue);
    lib.played(blue);
    lib.played(amber);
    final pl = lib.savePlaylist('Drive', [blue, amber])!;
    final playsBefore = lib.plays[blue];
    final lastBefore = lib.lastPlayed[blue];

    // Card out: the folder does not exist at the next scan.
    card.renameSync(away.path);
    final gone = await lib.scan(card);
    debugPrint('RESCAN away: removed=${gone.removed} entries=${lib.length}');
    expect(lib.entries, isEmpty, reason: 'nothing under the card is known');
    expect(lib.favorites, contains(blue), reason: 'favourite kept');
    expect(lib.plays[blue], playsBefore, reason: 'play count kept');
    expect(lib.lastPlayed[blue], lastBefore, reason: 'last played kept');
    expect(lib.recent, containsAll([blue, amber]), reason: 'recent kept');
    final p = lib.playlistById(pl.id)!;
    expect(p.paths, [blue, amber], reason: 'playlist rows kept');
    expect(lib.missingIn(p), [blue, amber], reason: 'shown as missing');
    expect(lib.favoriteEntries(), isEmpty, reason: 'no phantom rows');

    // Card back.
    away.renameSync(card.path);
    final back = await lib.scan(card);
    debugPrint('RESCAN back: added=${back.added} entries=${lib.length} '
        'addedMs same=${lib.entries[blue]!.addedMs == addedBefore}');
    expect(back.added, 2);
    expect(lib.favoriteEntries().map((e) => e.path), [blue],
        reason: 'the favourite is a row again');
    expect(lib.plays[blue], playsBefore);
    expect(lib.missingIn(lib.playlistById(pl.id)!), isEmpty,
        reason: 'playlist rows resolve again');
    expect(lib.smart(GxSmart.favorites).map((e) => e.path), [blue]);
  });

  test('the marks also survive a save and load while the card is out',
      () async {
    final lib = GxLibrary();
    await lib.scan(card);
    final blue = lib.entries.keys.firstWhere((k) => k.contains('Blue Hour'));
    lib.toggleFavorite(blue);
    card.renameSync(away.path);
    await lib.scan(card);
    final reloaded = GxLibrary.fromJson(lib.toJson());
    away.renameSync(card.path);
    await reloaded.scan(card);
    expect(reloaded.favoriteEntries().map((e) => e.path), [blue]);
  });
}
