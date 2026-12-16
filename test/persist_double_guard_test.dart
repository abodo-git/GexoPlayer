// A test that runs the page with persistence gives it somewhere to write.
//
// gate: guard
//
// `persist: true` makes PlayerPage load its tag edits from the app support
// directory. A widget test has no plugins, so unless the test stubs
// path_provider or injects a tagsFile, that load fails and the frame carries
// "Your tag edits could not be loaded" - a banner about edits the test never
// made. It was found by looking at a screenshot of a first run, where a banner
// about tag edits on a fresh install made no sense; four test files were running
// that way, and each of them was measuring a screen the app never shows.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// A file that runs the page with persistence and gives it a place to write.
bool _writes(String text) =>
    text.contains('stubPathProvider') || text.contains('tagsFile:');

void main() {
  test('a test that pumps the page with persist: true gives it a place to '
      'write', () {
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('persist_double_guard_test.dart'))
        .toList();

    final users = [
      for (final f in files)
        if (f.readAsStringSync().contains('persist: true')) p.basename(f.path),
    ];
    // The scan has to be reading real code: these files do run the page with
    // persistence, so a scan that finds none of them is a test of nothing.
    expect(users.length, greaterThan(5),
        reason: 'scanned ${files.length} test files and found ${users.length} '
            'that run the page with persistence');

    final bare = [
      for (final f in files)
        if (f.readAsStringSync().contains('persist: true') &&
            !_writes(f.readAsStringSync()))
          p.basename(f.path),
    ];
    expect(bare, isEmpty,
        reason: 'call stubPathProvider() or pass a tagsFile, or the page fails '
            'to load its tag edits and every frame says so: $bare');
  });

  test('the scan catches the shape it exists for', () {
    final dir = Directory.systemTemp.createTempSync('gexo_persist_double_');
    addTearDown(() => deleteTestDir(dir));
    final planted = File(p.join(dir.path, 'planted_test.dart'))
      ..writeAsStringSync('PlayerPage(backend: FakeBackend(), '
          'persist: true);\n');
    final text = planted.readAsStringSync();
    expect(text.contains('persist: true'), isTrue);
    expect(_writes(text), isFalse,
        reason: 'the planted file is the shape the guard refuses');
  });
}
