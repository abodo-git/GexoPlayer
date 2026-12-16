import 'package:flutter_test/flutter_test.dart';

import '../tool/guard_gate.dart';

/// The guard set and the line that reports it, driven in process with planted
/// input. No shell is spawned: the decision is a function over data, so the
/// cases measure the logic and nothing about the platform's bash.
///
/// Two things are held here, and they are the two that matter to the cycle:
///   - the set is derived from the test directory, so a guard test added
///     tomorrow runs tomorrow and one deleted stops being named - and the line
///     names every file that ran, so a set that loses one reads as a shorter
///     line rather than as a shorter silence;
///   - a guard that fails turns the line red, and so does a run that failed
///     without saying so, and so does an empty set. A check that cannot fail is
///     the defect this whole file exists for.
void main() {
  test('the set is every guard test in the directory, and only those', () {
    final set = guardTests({
      'audio_engine_test.dart': 'import ...;',
      'unawaited_guard_test.dart': 'import ...;',
      'workflow_guard_test.dart': 'import ...;',
      'path_shape_guard_test.dart': 'import ...;',
      'support.dart': 'class Support {}',
    });
    expect(set, [
      'test/path_shape_guard_test.dart',
      'test/unawaited_guard_test.dart',
      'test/workflow_guard_test.dart',
    ]);
  });

  test('a guard test added to the directory is in the set the same day', () {
    // The plant: a name nobody wrote into the gate. A set kept as a list would
    // miss it, and the line would be shorter without saying so.
    final set = guardTests({'a_new_guard_test.dart': 'import ...;'});
    expect(set, ['test/a_new_guard_test.dart']);
  });

  test('a rule test that follows no naming rule is in the set by its marker',
      () {
    // The guard that caught the second failure of that evening was
    // comment_refs_test.dart, which ends in no guard suffix. A suffix alone
    // would have left it out of the cycle it was needed in.
    final set = guardTests({
      'comment_refs_test.dart': '// gate: guard\nimport ...;',
      'queue_edit_test.dart': 'import ...;',
    });
    expect(set, ['test/comment_refs_test.dart']);
    expect(guardName(set.single), 'comment_refs',
        reason: 'the line names it by what it holds, not by its file name');
  });

  test('a passing run names every file it ran', () {
    final result = readGuardResult(
      files: [
        'test/log_teardown_guard_test.dart',
        'test/unawaited_guard_test.dart',
      ],
      output: '00:08 +26: All tests passed!',
      exitCode: 0,
    );
    expect(result.ok, isTrue);
    expect(result.line, contains('log_teardown'));
    expect(result.line, contains('unawaited'));
    expect(result.line, contains('26 tests'));
    expect(result.line, contains('pass'));
    expect(result.line, isNot(contains('FAIL')));
  });

  test('a failing guard turns the line red, and says how many', () {
    final result = readGuardResult(
      files: ['test/unawaited_guard_test.dart'],
      output: '00:00 +0 -1: Some tests failed.\n'
          '  test/unawaited_guard_test.dart: lib/ has no unawaited',
      exitCode: 1,
    );
    expect(result.ok, isFalse);
    expect(result.line, contains('FAIL'));
    expect(result.line, contains('1 failing'));
  });

  test('a run that failed without a failing count is still red', () {
    // flutter test can exit non-zero without ever printing a -N, and a line
    // that read that as a pass would be the check that cannot fail.
    final result = readGuardResult(
      files: ['test/unawaited_guard_test.dart'],
      output: 'Failed to load test/unawaited_guard_test.dart',
      exitCode: 1,
    );
    expect(result.ok, isFalse);
    expect(result.line, contains('FAIL'));
  });

  test('an empty set is not a pass', () {
    final result = readGuardResult(
      files: const [],
      output: '00:00 +0: All tests passed!',
      exitCode: 0,
    );
    expect(result.ok, isFalse);
    expect(result.line, contains('none found'));
  });
}
