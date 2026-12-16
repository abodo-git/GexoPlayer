import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';


GxEntry _add(GxLibrary lib, String path, String title, {int addedMs = 0}) {
  final e = GxEntry(path, title)..addedMs = addedMs;
  lib.entries[path] = e;
  return e;
}

void main() {
  group('a smart list follows the data it is made of', () {
    test('a favourite appears in Favourites and a second tap removes it', () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha');
      _add(lib, '/m/b.mp3', 'Beta');
      expect(lib.smart(GxSmart.favorites), isEmpty);

      lib.toggleFavorite('/m/a.mp3');
      expect(lib.smart(GxSmart.favorites).map((e) => e.title), ['Alpha']);

      lib.toggleFavorite('/m/a.mp3');
      expect(lib.smart(GxSmart.favorites), isEmpty);
    });

    test('a play moves the track into Most played and to the front of Recent',
        () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha');
      _add(lib, '/m/b.mp3', 'Beta');
      expect(lib.smart(GxSmart.mostPlayed), isEmpty);
      expect(lib.smart(GxSmart.recentlyPlayed), isEmpty);

      lib.played('/m/a.mp3');
      expect(lib.smart(GxSmart.mostPlayed).single.title, 'Alpha');
      expect(lib.smart(GxSmart.recentlyPlayed).single.title, 'Alpha');

      lib.played('/m/b.mp3');
      expect(
        lib.smart(GxSmart.recentlyPlayed).map((e) => e.title),
        ['Beta', 'Alpha'],
      );
      // Beta has one play, Alpha has one: the tie breaks by title.
      expect(
        lib.smart(GxSmart.mostPlayed).map((e) => e.title),
        ['Alpha', 'Beta'],
      );
    });

    test('Most played orders by count, not by how recent the play was', () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha');
      _add(lib, '/m/b.mp3', 'Beta');
      lib.played('/m/a.mp3');
      lib.played('/m/a.mp3');
      lib.played('/m/a.mp3');
      lib.played('/m/b.mp3');

      expect(
        lib.smart(GxSmart.mostPlayed).map((e) => e.title),
        ['Alpha', 'Beta'],
        reason: 'three plays beat one, however recently the one was',
      );
    });

    test('an entry that leaves the library leaves the list and comes back',
        () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha');
      lib.played('/m/a.mp3');
      expect(lib.smart(GxSmart.mostPlayed).single.title, 'Alpha');

      final gone = lib.forgetEntries(['/m/a.mp3']);
      expect(lib.smart(GxSmart.mostPlayed), isEmpty);

      lib.restoreEntries(gone);
      expect(lib.smart(GxSmart.mostPlayed).single.title, 'Alpha');
    });

    test('Recently added follows a new entry', () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha', addedMs: 1);
      _add(lib, '/m/b.mp3', 'Beta', addedMs: 2);
      expect(lib.smart(GxSmart.recentlyAdded).first.title, 'Beta');
    });
  });

  group('the list is computed once per revision', () {
    test('the same revision hands back the same list', () {
      final lib = GxLibrary();
      for (var i = 0; i < 50; i++) {
        _add(lib, '/m/$i.mp3', 'Track $i', addedMs: i);
      }
      expect(identical(lib.smart(GxSmart.recentlyAdded),
          lib.smart(GxSmart.recentlyAdded)), isTrue);
    });

    test('a play is a new revision, so the list is not the cached one', () {
      final lib = GxLibrary();
      _add(lib, '/m/a.mp3', 'Alpha');
      _add(lib, '/m/b.mp3', 'Beta');
      final before = lib.smart(GxSmart.mostPlayed);
      lib.played('/m/b.mp3');
      final after = lib.smart(GxSmart.mostPlayed);
      expect(identical(before, after), isFalse);
      expect(after.single.title, 'Beta');
    });

    test('the list is read-only, so a caller cannot edit the cache', () {
      final lib = GxLibrary();
      final e = _add(lib, '/m/a.mp3', 'Alpha', addedMs: 1);
      final list = lib.smart(GxSmart.recentlyAdded);
      expect(() => list.add(e), throwsUnsupportedError);
      expect(() => list.clear(), throwsUnsupportedError);
    });
  });

  test('forty thousand entries: the answers are right and the cost is printed',
      () {
    final lib = GxLibrary();
    for (var i = 0; i < 40000; i++) {
      final p = '/lib/t$i.mp3';
      _add(lib, p, 'Track $i', addedMs: i);
      if (i % 3 == 0) lib.favorites.add(p);
      if (i % 5 == 0) lib.plays[p] = i % 7;
    }

    for (final kind in GxSmart.values) {
      lib.smart(kind); // warm
      final sw = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        lib.smart(kind);
      }
      sw.stop();
      // ignore: avoid_print
      print('SMART_SCALE ${kind.name} '
          '${(sw.elapsedMicroseconds / 20).toStringAsFixed(1)}us');
    }

    expect(lib.smart(GxSmart.favorites).length, 13334);
    expect(lib.smart(GxSmart.recentlyAdded).length, 40000);
    expect(lib.smart(GxSmart.recentlyAdded).first.title, 'Track 39999');
    // Every fifth track was given a count, and 1143 of those counts are zero
    // (the ones whose index is also a multiple of seven), so 8000 - 1143.
    expect(lib.smart(GxSmart.mostPlayed).length, 6857);
    final top = lib.smart(GxSmart.mostPlayed).first;
    expect(lib.plays[top.path], 6);
  });
}
