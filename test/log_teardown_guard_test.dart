import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// A test that points the log at a temporary file and then deletes the
/// directory has to close the log first.
///
/// The log writes without being awaited, on purpose: a log line must never be
/// the reason playback fails. So a write can still hold the file open when the
/// test ends, and on Windows deleting the directory underneath it fails with
/// "being used by another process". It happened in crash_log_test, then in
/// window_size_test on a loaded runner, and it would have gone on appearing in
/// the rest one file at a time. `deleteTestDir` closes the log and then
/// deletes; this fails when a file that uses the log does not go through it.
void main() {
  /// Files that point the log at a test path and are right not to call
  /// `deleteTestDir`, each with the reason and the date it was judged.
  const allowed = <({String file, String why})>[
    (
      file: 'app_log_test.dart',
      why: 'never deletes a directory: it writes to a file it keeps for the '
          'length of the test and lets the OS reclaim the temp dir',
    ),
    (
      file: 'load_failure_test.dart',
      why: 'its delete is inside a catch-all, so a held handle cannot fail the '
          'test; closing there would wait five seconds a test for nothing',
    ),
  ];
  const allowedCount = 2;

  List<String> filesUsingLog(List<File> files) => [
        for (final f in files)
          if (f.readAsStringSync().contains('GxAppLog.useForTesting('))
            p.basename(f.path),
      ];

  test('every test that points the log at a temp path deletes through the '
      'helper that closes it', () {
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('log_teardown_guard_test.dart'))
        .toList();
    expect(files.length, greaterThan(150),
        reason: 'scanned ${files.length} test files');

    final users = filesUsingLog(files);
    // The scan has to be looking at real code: several files do use the log.
    expect(users, isNotEmpty, reason: 'no file points the log at a test path');

    final unexplained = [
      for (final f in files)
        if (users.contains(p.basename(f.path)) &&
            !f.readAsStringSync().contains('deleteTestDir(') &&
            !allowed.any((a) => a.file == p.basename(f.path)))
          p.basename(f.path),
    ];
    expect(unexplained, isEmpty,
        reason: 'delete the directory with deleteTestDir, which closes the log '
            'first, or add an allow-list entry with the reason: $unexplained');

    // An allow-list entry that no longer describes a real file is a reason
    // that has gone stale.
    final names = {for (final f in files) p.basename(f.path)};
    final stale = [
      for (final a in allowed)
        if (!names.contains(a.file) || !users.contains(a.file)) a.file,
    ];
    expect(stale, isEmpty, reason: 'stale allow-list entries: $stale');
  });

  test('the allow-list cannot grow without being noticed', () {
    expect(allowed, hasLength(allowedCount),
        reason: 'a new entry needs a reason and a date and this count going up '
            'in the same commit');
    for (final a in allowed) {
      expect(a.why.trim(), isNotEmpty, reason: '${a.file} has no reason');
    }
  });

  test('the scan catches the shape it exists for', () {
    final dir = Directory.systemTemp.createTempSync('gexo_log_teardown_');
    addTearDown(() => deleteTestDir(dir));
    final planted = File(p.join(dir.path, 'planted_test.dart'))
      ..writeAsStringSync('GxAppLog.useForTesting(File("x"));\n'
          'dir.deleteSync(recursive: true);\n');
    expect(filesUsingLog([planted]), hasLength(1));
    expect(planted.readAsStringSync().contains('deleteTestDir('), isFalse,
        reason: 'the planted file is the shape the guard refuses');
  });
}
