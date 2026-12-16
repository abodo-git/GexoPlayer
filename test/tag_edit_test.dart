import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => GxTagOverrides.instance = GxTagOverrides());

  test('edits round trip, ignore junk, and layer over tags', () {
    final o = GxTagOverrides()
      ..set('/a.mp3', const GxTagEdit(title: 'New', artist: 'Me', year: 1999));
    final back = GxTagOverrides.fromJson(o.toJson());
    expect(back.of('/a.mp3')!.title, 'New');
    expect(back.of('/a.mp3')!.year, 1999);
    expect(
      GxTagOverrides.fromJson({
        'edits': {
          '/b': 5,
          '/c': {'year': -3},
        },
      }).edits,
      isEmpty,
    );
    expect(GxTagOverrides.fromJson('nonsense').edits, isEmpty);

    final t = GxTrack('/a.mp3', 'Old')..album = 'Keep';
    back.applyTo(t);
    expect(t.title, 'New');
    expect(t.artist, 'Me');
    expect(t.album, 'Keep'); // untouched fields stay
    back.set('/a.mp3', const GxTagEdit()); // empty edit removes
    expect(back.of('/a.mp3'), isNull);
  });

  // A change that only lives in memory passes the first check and fails the
  // second, so this drives the file: set an edit, save it the way the app
  // saves it, load it back into a fresh instance the way the app loads it on
  // the next start, and read the title off a track built from the entry.
  test('every field of an edit comes back from the file', () async {
    // The round trip above proves a title survives. A save that keeps the title
    // and drops the year, the album or the track number is the same defect with
    // a smaller footprint, so this compares the whole set, read from the file.
    final tmp = Directory.systemTemp.createTempSync('gxtagsfull');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File(p.join(tmp.path, 'tags.json'));

    final before = GxTagOverrides()
      ..set(
        '/m/one.mp3',
        const GxTagEdit(
          title: 'Title',
          artist: 'Artist',
          album: 'Album',
          genre: 'Jazz',
          year: 1999,
          trackNumber: 4,
        ),
      )
      ..set('/m/two.mp3', const GxTagEdit(artist: 'Only the artist'));
    expect(await before.save(f), isNull, reason: 'the save reported no error');

    final after = await GxTagOverrides.load(f);
    expect(after.unreadable, isFalse);
    expect(after.toJson(), before.toJson(),
        reason: 'what the file gives back has to be what went in');
    final e = after.of('/m/one.mp3')!;
    expect([e.title, e.artist, e.album, e.genre, e.year, e.trackNumber],
        ['Title', 'Artist', 'Album', 'Jazz', 1999, 4]);
    expect(after.of('/m/two.mp3')!.title, isNull,
        reason: 'a field the person did not set stays unset, not blank');
    expect(after.of('/m/two.mp3')!.artist, 'Only the artist');
  });

  test('a tag edit survives a save and a restart', () async {
    final tmp = Directory.systemTemp.createTempSync('gxtags');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File(p.join(tmp.path, 'tags.json'));

    final before = GxTagOverrides()
      ..set('/m/amber.flac', const GxTagEdit(title: 'Amber (live)', artist: 'A'));
    await before.save(f);
    expect(f.existsSync(), isTrue, reason: 'the save reached the disk');

    final after = await GxTagOverrides.load(f);
    final t = GxTrack.fromPath('/m/amber.flac')..title = 'Amber';
    after.applyTo(t);
    expect(t.title, 'Amber (live)');
    expect(t.artist, 'A');
  });

  // The same, for the other direction: a clear has to reach the file too, or
  // the next start brings the old value back.
  test('a cleared edit stays cleared after a restart', () async {
    final tmp = Directory.systemTemp.createTempSync('gxtags');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File(p.join(tmp.path, 'tags.json'));

    final o = GxTagOverrides()
      ..set('/m/amber.flac', const GxTagEdit(title: 'Typo'));
    await o.save(f);
    o.clear('/m/amber.flac');
    await o.save(f);

    final after = await GxTagOverrides.load(f);
    final t = GxTrack.fromPath('/m/amber.flac')..title = 'Amber';
    after.applyTo(t);
    expect(t.title, 'Amber', reason: 'the clear reached the file');
  });

  // A save that fails must say so. Before this, save swallowed the error and
  // the person was told nothing: the title changed on screen and the edit was
  // gone at the next start.
  test('a save that cannot write reports the failure instead of hiding it',
      () async {
    final tmp = Directory.systemTemp.createTempSync('gxtags');
    addTearDown(() => tmp.deleteSync(recursive: true));
    // A directory where the file should be: the write cannot replace it.
    final blocked = Directory(p.join(tmp.path, 'tags.json'))..createSync();

    final o = GxTagOverrides()..set('/m/a.mp3', const GxTagEdit(title: 'New'));
    final err = await o.save(File(blocked.path));
    expect(err, isNotNull, reason: 'the failure is reported');
  });

  test('an unreadable file is not the same answer as no file', () async {
    final tmp = Directory.systemTemp.createTempSync('gxtags');
    addTearDown(() => tmp.deleteSync(recursive: true));

    final missing = await GxTagOverrides.load(File(p.join(tmp.path, 'none.json')));
    expect(missing.unreadable, isFalse, reason: 'missing means no edits');
    expect(missing.edits, isEmpty);

    final bad = File(p.join(tmp.path, 'tags.json'))..writeAsStringSync('{ not json');
    final broken = await GxTagOverrides.load(bad);
    expect(broken.unreadable, isTrue,
        reason: 'a file that cannot be read is not "no edits"');
  });

  test('a save refuses to write over a file it could not read', () async {
    final tmp = Directory.systemTemp.createTempSync('gxtags');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final f = File(p.join(tmp.path, 'tags.json'))..writeAsStringSync('{ not json');
    final before = f.readAsStringSync();

    final broken = await GxTagOverrides.load(f);
    final err = await broken.save(f);
    expect(err, isNotNull, reason: 'it says why it did not write');
    expect(f.readAsStringSync(), before, reason: 'the file is untouched');
  });

  test('library entry edits regroup artists and genres', () {
    final lib = GxLibrary();
    lib.entries['/1'] = GxEntry('/1', 'x', artist: 'A', genre: 'Pop');
    lib.applyEdit('/1', const GxTagEdit(artist: 'B', genre: 'Jazz'));
    expect(lib.artists().single.name, 'B');
    expect(lib.genres().single.name, 'Jazz');
  });

  testWidgets('edit tags dialog changes the shown title and can reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip(tr('Track actions')).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tag-title')),
      'Renamed Song',
    );
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Renamed Song'), findsWidgets);
    expect(GxTagOverrides.instance.edits.length, 1);
  });

  // The failure path, driven through the real page. The write is replaced
  // because real file IO started in a widget test never completes on its fake
  // clock; what this covers is what the screen does when the write fails, and
  // the write itself is covered by the unit tests above.
  testWidgets('a failed tag save keeps the dialog open and puts the row back, '
      'and the next save still wins', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    var fail = true;

    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          // An injected tags file is what makes the page take the write path;
          // the write itself is replaced, because real file IO started inside a
          // widget test never completes on its fake clock.
          tagsFile: File(p.join(Directory.systemTemp.path, 'gx-tags-unused.json')),
          saveTags: (file) async => fail ? 'disk full' : null,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip(tr('Track actions')).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tag-title')), 'First Try');
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tag-save-error')), findsOneWidget,
        reason: 'the failure is shown where the change was made');
    expect(find.byKey(const ValueKey('tag-title')), findsOneWidget,
        reason: 'the dialog stays open');
    expect(GxTagOverrides.instance.edits.isEmpty, isTrue,
        reason: 'the failed edit is not left in memory as if it had saved');

    // The second attempt works, and the second value is the one that shows.
    fail = false;
    await tester.enterText(find.byKey(const ValueKey('tag-title')), 'Second Try');
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tag-save-error')), findsNothing);
    expect(find.byKey(const ValueKey('tag-title')), findsNothing,
        reason: 'the dialog closed on a save that worked');
    expect(find.textContaining('Second Try'), findsWidgets);
    expect(find.textContaining('First Try'), findsNothing);
  });

  testWidgets('reset to file tags can be undone whole', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pump();
    // Edit three fields, not one: the undo has to bring back every field the
    // reset replaced, not only the one the toast or the dialog shows.
    await tester.tap(find.byTooltip(tr('Track actions')).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tag-title')), 'Edited');
    await tester.enterText(find.byKey(const ValueKey('tag-artist')), 'Editor');
    await tester.enterText(find.byKey(const ValueKey('tag-album')), 'Record');
    await tester.tap(find.byKey(const ValueKey('tag-save')));
    await tester.pumpAndSettle();
    final path = demoTracks()[1].path;
    final before = GxTagOverrides.instance.of(path)!;
    expect(before.title, 'Edited');
    expect(before.artist, 'Editor');
    expect(before.album, 'Record');

    // Reset clears the override: the file's own tags come back.
    await tester.tap(find.byTooltip(tr('Track actions')).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tag-reset')));
    await tester.pumpAndSettle();
    expect(GxTagOverrides.instance.of(path), isNull);
    expect(find.text('Undo'), findsOneWidget);

    // Undo puts every field back.
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final after = GxTagOverrides.instance.of(path);
    expect(after, isNotNull);
    expect(after!.title, 'Edited');
    expect(after.artist, 'Editor');
    expect(after.album, 'Record');
  });
}
