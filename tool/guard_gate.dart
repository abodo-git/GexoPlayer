/// The guard tests, and whether a run of them passed, as plain Dart with no
/// I/O of its own.
///
/// The files whose names end in `_guard_test.dart` hold the rules the rest of
/// the work depends on: the unawaited rule, the path shape, the log teardown,
/// the semantics finder and the workflow guard. They used to run only when a
/// change happened to land in the shard that holds them. The engine change at
/// e2987af passed the analyzer, shard 1 and ten adjacent files locally and was
/// refused on Windows by the unawaited guard: the local line had a hole where
/// the guard tests live.
///
/// They are seconds of work, so the gate runs them every cycle. This is the
/// part that says which ones ran and whether they passed, as a function over
/// data, so its own test does not need a shell - the lesson from
/// gate_shards.dart, where a test that spawned bash reported nothing at all on
/// Windows.
library;

/// The guard tests in [names], a listing of the test directory's file names.
///
/// Derived from the directory rather than typed into a list: a guard test added
/// tomorrow is in the set the same day, and one deleted is gone from the line
/// rather than silently still named.
List<String> guardTests(Iterable<String> names) {
  final out = names
      .where((n) => n.endsWith('_guard_test.dart'))
      .map((n) => 'test/$n')
      .toList()
    ..sort();
  return out;
}

/// What a run of [files] said, from its output and its exit code.
///
/// [output] is `flutter test`'s own output. The counts come from its last
/// progress line, `+passed ~skipped -failed`, which is the only place it states
/// them. The line names every file that ran, so a set that loses one reads as a
/// shorter line rather than as a shorter silence, and it says `FAIL` when
/// anything failed - and when the set is empty, because a set that ran nothing
/// is not a pass.
({String line, bool ok}) readGuardResult({
  required List<String> files,
  required String output,
  required int exitCode,
}) {
  if (files.isEmpty) {
    return (
      line: 'guard tests: none found - a set that ran nothing is not a pass',
      ok: false,
    );
  }
  final progress = RegExp(r'\+(\d+)(?: ~(\d+))?(?: -(\d+))?');
  final matches = progress.allMatches(output).toList();
  final last = matches.isEmpty ? null : matches.last;
  final tests = int.parse(last?.group(1) ?? '0');
  final failing = int.parse(last?.group(3) ?? '0');
  final ok = exitCode == 0 && failing == 0;
  final names = files.map(guardName).join(', ');
  return (
    line: 'guard tests: $names - $tests tests, $failing failing, '
        '${ok ? 'pass' : 'FAIL'}',
    ok: ok,
  );
}

/// The short name of a guard test file: `test/unawaited_guard_test.dart` reads
/// as `unawaited` in the line, which is what a person looking at a failure
/// wants to see.
String guardName(String path) =>
    path.split('/').last.replaceAll('_guard_test.dart', '');
