/// The guard tests, and whether a run of them passed, as plain Dart with no
/// I/O of its own.
///
/// The guard tests hold the rules the rest of the work depends on: the
/// unawaited rule, the path shape, the log teardown, the semantics finder, the
/// workflow guard, and the rule that every path named in a comment exists. They
/// used to run only when a change happened to land in the shard that holds
/// them. Two engine changes in one evening passed the analyzer, shard 1 and ten
/// adjacent files locally and were refused on Windows - first by the unawaited
/// guard, then by the comment-paths guard - so the local line had a hole where
/// the guard tests live.
///
/// They are seconds of work, so the gate runs them every cycle. This is the
/// part that says which ones ran and whether they passed, as a function over
/// data, so its own test does not need a shell - the lesson from
/// gate_shards.dart, where a test that spawned bash reported nothing at all on
/// Windows.
library;

/// The line a test file carries to be in the guard set, anywhere in its first
/// few lines: `// gate: guard`.
///
/// A marker rather than a list, because the set has to grow without anyone
/// editing the gate, and a name suffix alone was not enough: the guard that
/// caught the second failure that evening was `comment_refs_test.dart`, which
/// follows no naming rule at all. A test file that holds a rule says so.
const guardMarker = '// gate: guard';

/// The guard tests in [sources], which maps a test file's name to the text at
/// the top of it.
///
/// A file is in the set when its name ends in `_guard_test.dart` - the shape
/// the first five share - or when it carries [guardMarker]. Both are read from
/// the directory: nothing here is a list somebody maintains.
List<String> guardTests(Map<String, String> sources) {
  final out = sources.entries
      .where((e) =>
          e.key.endsWith('_guard_test.dart') || e.value.contains(guardMarker))
      .map((e) => 'test/${e.key}')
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
String guardName(String path) {
  final name = path.split('/').last;
  for (final suffix in ['_guard_test.dart', '_test.dart']) {
    if (name.endsWith(suffix)) {
      return name.substring(0, name.length - suffix.length);
    }
  }
  return name;
}
