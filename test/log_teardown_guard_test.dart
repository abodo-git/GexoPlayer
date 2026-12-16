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

  /// Deletes that are not teardowns, each with the reason and the date it was
  /// judged. A test that removes a directory in the middle of its own body is
  /// doing it on purpose and does not need the log closed first.
  const inlineDeletes = <({String file, String contains, String why})>[
    (
      file: 'fold_sites_test.dart',
      contains: 'dir.deleteSync(recursive: true)',
      why: 'a planted directory removed inside the test that made it',
    ),
    (
      file: 'load_failure_test.dart',
      contains: 'tmp.deleteSync(recursive: true)',
      why: 'the teardown delete sits inside a catch-all, so a held handle '
          'cannot fail the test and closing there would wait for nothing',
    ),
    (
      file: 'missing_row_fit_test.dart',
      contains: 'goneDir.deleteSync(recursive: true)',
      why: 'a directory removed mid-test to make its files vanish',
    ),
    (
      file: 'vanished_folder_test.dart',
      contains: 'dir.deleteSync(recursive: true)',
      why: 'the test removes the folder on purpose: that is what it is about',
    ),
  ];
  const inlineDeletesCount = 4;

  test('no test deletes a directory except through the helper or on purpose', () {
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('log_teardown_guard_test.dart'))
        .toList();
    final raw = <({String file, int line, String text})>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('deleteSync(recursive: true)')) {
          raw.add((file: p.basename(f.path), line: i + 1, text: lines[i].trim()));
        }
      }
    }
    expect(raw, isNotEmpty,
        reason: 'the allowed deletes are still there, so a scan that finds '
            'nothing is not reading the tree');
    final unexplained = raw
        .where((r) => !inlineDeletes
            .any((a) => r.file == a.file && r.text.contains(a.contains)))
        .toList();
    expect(unexplained, isEmpty,
        reason: 'delete a temp directory with deleteTestDir, which closes the '
            'log first, or add an allow-list entry with the reason:\n'
            '${unexplained.map((r) => '${r.file}:${r.line}: ${r.text}').join('\n')}');
    final stale = inlineDeletes
        .where((a) => !raw.any((r) => r.file == a.file && r.text.contains(a.contains)))
        .map((a) => '${a.file}: ${a.contains}')
        .toList();
    expect(stale, isEmpty, reason: 'stale allow-list entries: $stale');
    expect(inlineDeletes, hasLength(inlineDeletesCount),
        reason: 'a new entry needs a reason, a date and this count going up in '
            'the same commit');
  });

  /// A synchronous read of the app log in a test is a read against a clock: the
  /// line may still be in flight. It cost a Windows run - settings_persist_test
  /// read the file after 100 ms and the second recovery line had not landed
  /// there - and the same shape sat in two other files that had been passing by
  /// luck. `readLog` waits for the writes themselves.
  test('a test reads the app log through the helper that waits for it', () {
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('log_teardown_guard_test.dart'))
        .toList();
    final re = RegExp(r'\w*[Ll]og\w*\.readAsStringSync\(');
    final reads = <({String file, int line, String text})>[];
    for (final f in files) {
      if (!f.readAsStringSync().contains('GxAppLog.useForTesting(')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (re.hasMatch(lines[i])) {
          reads.add(
              (file: p.basename(f.path), line: i + 1, text: lines[i].trim()));
        }
      }
    }
    expect(reads, isEmpty,
        reason: 'read the log with readLog, which waits for the writes to '
            'finish, instead of reading it against a clock:\n'
            '${reads.map((r) => '${r.file}:${r.line}: ${r.text}').join('\n')}');

    // The scan has to catch the shape it exists for, or it is a test of
    // nothing: a planted file that reads the log directly.
    final dir = Directory.systemTemp.createTempSync('gexo_log_read_');
    addTearDown(() => deleteTestDir(dir));
    final planted = File(p.join(dir.path, 'planted_read_test.dart'))
      ..writeAsStringSync('GxAppLog.useForTesting(File("x"));\n'
          'final t = log.readAsStringSync();\n');
    final caught = [
      for (final l in planted.readAsLinesSync())
        if (re.hasMatch(l)) l,
    ];
    expect(caught, hasLength(1),
        reason: 'the planted file is the shape the guard refuses');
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
