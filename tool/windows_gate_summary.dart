import 'dart:convert';
import 'dart:io';

/// The counts from the expanded reporter's terminal status, never from a test
/// name, a diagnostic, or a progress line from an interrupted run.
({int passed, int failed, int skipped, String status})? readGateResult(
  String log,
) {
  final terminal = RegExp(
    r'^\d{2,}:\d{2} \+(\d+)(?: ~(\d+))?(?: -(\d+))?: '
    r'(All tests passed!|All tests skipped\.|Some tests failed\.)$',
  );
  final ansiColor = RegExp(r'\x1b\[[0-9;]*m');
  for (final line in const LineSplitter().convert(log).reversed) {
    final text = line.replaceAll(ansiColor, '').trimRight();
    if (text == 'No tests ran.') {
      return (passed: 0, failed: 0, skipped: 0, status: text);
    }
    final match = terminal.firstMatch(text);
    if (match != null) {
      return (
        passed: int.parse(match[1]!),
        skipped: int.parse(match[2] ?? '0'),
        failed: int.parse(match[3] ?? '0'),
        status: match[4]!,
      );
    }
  }
  return null;
}

/// What stops the counts being a verdict, or null when they are one.
///
/// The gate exists so a red tree cannot look green, and two states wear a
/// green colour without being one: a run whose report never arrived, and a run
/// that measured nothing. Both are read here, so the job's own step fails on
/// them instead of leaving a summary that says "unavailable" under a green tick.
String? gateProblem(
  ({int passed, int failed, int skipped, String status})? result,
) {
  if (result == null) return 'no terminal test report in the log';
  if (result.passed + result.failed == 0) {
    return 'no test completed (${result.status})';
  }
  if (result.failed > 0) return 'the report says ${result.failed} failed';
  return null;
}

/// The exit code the job is coloured by: zero only when the counts are a
/// verdict. Kept beside [gateProblem] so the message and the colour cannot
/// disagree.
int gateExitCode(
  ({int passed, int failed, int skipped, String status})? result,
) => gateProblem(result) == null ? 0 : 1;

void main(List<String> args) {
  final file = File(args.single);
  final result = file.existsSync()
      ? readGateResult(
          utf8.decode(file.readAsBytesSync(), allowMalformed: true),
        )
      : null;
  if (result == null) {
    stdout.writeln('- result: unavailable (no terminal test report)');
  } else {
    stdout
      ..writeln('- result: ${result.status}')
      ..writeln('- tests completed: ${result.passed + result.failed}')
      ..writeln('- passed: ${result.passed}')
      ..writeln('- failed: ${result.failed}')
      ..writeln('- skipped: ${result.skipped}');
  }
  final problem = gateProblem(result);
  if (problem != null) stderr.writeln('FAIL: $problem');
  exitCode = gateExitCode(result);
}
