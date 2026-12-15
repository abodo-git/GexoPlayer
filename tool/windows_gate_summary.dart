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

void main(List<String> args) {
  final file = File(args.single);
  final result = file.existsSync()
      ? readGateResult(
          utf8.decode(file.readAsBytesSync(), allowMalformed: true),
        )
      : null;
  if (result == null) {
    stdout.writeln('- result: unavailable (no terminal test report)');
    return;
  }
  stdout
    ..writeln('- result: ${result.status}')
    ..writeln('- tests completed: ${result.passed + result.failed}')
    ..writeln('- passed: ${result.passed}')
    ..writeln('- failed: ${result.failed}')
    ..writeln('- skipped: ${result.skipped}');
}
