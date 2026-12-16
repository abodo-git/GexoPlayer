// A library that fails to save has to say so.
//
// Before this, GxLibraryStore.save swallowed every failure with an empty
// catch: the playlists, tags and ratings the person just changed were written
// nowhere, the screen looked exactly as it does when they were saved, and the
// next launch brought the old ones back. That is the tag-save defect one layer
// down, and it is the one a user notices last and blames hardest.
//
// Two halves, because either alone is weak:
//   1. the store's own save says whether the write landed, proved against a
//      path that cannot be written;
//   2. the page says so on screen when it did not, and stays quiet when it
//      did - a notice that appears on every save is the same defect as none.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// A library store whose write always succeeds, in memory: a widget test's
/// clock never finishes real file IO, so the store is the seam.
class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary() : super(() async => throw StateError('unused in tests'));

  @override
  Future<GxLibrary> load() async => GxLibrary();

  @override
  Future<GxSaveResult> save(GxLibrary l) async => GxSaveResult.saved;
}

/// The same, with the write refused by the gate - never attempted.
class _RefusingLibrary extends GxLibraryStore {
  _RefusingLibrary() : super(() async => throw StateError('unused in tests'));

  @override
  Future<GxLibrary> load() async => GxLibrary();

  @override
  Future<GxSaveResult> save(GxLibrary l) async => GxSaveResult.refused;
}

/// The same, with the write failing.
class _FailingLibrary extends GxLibraryStore {
  _FailingLibrary() : super(() async => throw StateError('unused in tests'));

  @override
  Future<GxLibrary> load() async => GxLibrary();

  @override
  Future<GxSaveResult> save(GxLibrary l) async => GxSaveResult.failed;
}

Future<void> _pump(WidgetTester tester, GxLibraryStore store) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        // persist stays off: the library store alone makes the page save the
        // library, and leaving the state file out keeps this test about the
        // library.
        persist: false,
        libraryStore: store,
        initialTracks: demoTracks(),
        tagsFile: File('/tmp/gx-library-save-notice-no-such-file.json'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// A library change, driven through the screen: the tag editor's Save calls
/// the same _libChanged() every library edit goes through.
Future<void> _changeTheLibrary(WidgetTester tester) async {
  await tester.tap(find.byTooltip(tr('Track actions')).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit tags'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('tag-title')), 'Renamed');
  await tester.tap(find.byKey(const ValueKey('tag-save')));
  await tester.pumpAndSettle();
  // The library save is debounced by one second.
  await tester.pump(const Duration(milliseconds: 1100));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => GxTagOverrides.instance = GxTagOverrides());

  test('the store says whether the library reached the disk', () async {
    final tmp = Directory.systemTemp.createTempSync('gxlib');
    addTearDown(() => deleteTestDir(tmp));

    final ok = GxLibraryStore(() async => File(p.join(tmp.path, 'library.json')));
    final lib = GxLibrary()..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'A');
    expect(await ok.save(lib), GxSaveResult.saved);
    expect(File(p.join(tmp.path, 'library.json')).existsSync(), isTrue);

    // A directory where the file should be: the write cannot replace it.
    final blockedDir = Directory(p.join(tmp.path, 'blocked.json'))..createSync();
    final blocked = GxLibraryStore(() async => File(blockedDir.path));
    expect(
      await blocked.save(lib),
      GxSaveResult.failed,
      reason: 'a write that cannot land has to be reported, not swallowed',
    );

    // The third answer: the gate is holding, so nothing was attempted. That is
    // not a failure - it is a write that never happened - and the caller can
    // tell the two apart.
    final held = GxLibraryStore(() async => File(p.join(tmp.path, 'held.json')))
      ..hold('restoring');
    expect(await held.save(lib), GxSaveResult.refused);
    expect(File(p.join(tmp.path, 'held.json')).existsSync(), isFalse);
  });

  testWidgets('a library save that fails says so on screen', (tester) async {
    await _pump(tester, _FailingLibrary());
    await _changeTheLibrary(tester);
    expect(
      find.text('Your library could not be saved'),
      findsOneWidget,
      reason: 'the person has to be told the change was not saved',
    );
  });

  testWidgets('a library save that works says nothing', (tester) async {
    await _pump(tester, _MemoryLibrary());
    await _changeTheLibrary(tester);
    expect(
      find.text('Your library could not be saved'),
      findsNothing,
      reason: 'a notice on every save is the same defect as no notice',
    );
  });

  testWidgets('a refused write is not shown to the person', (tester) async {
    // Routine while a load holds the gate, and the same answer as a write that
    // landed as far as the screen is concerned.
    await _pump(tester, _RefusingLibrary());
    await _changeTheLibrary(tester);
    expect(
      find.text('Your library could not be saved'),
      findsNothing,
      reason: 'a write that was never attempted is not a failure to report',
    );
  });
}
