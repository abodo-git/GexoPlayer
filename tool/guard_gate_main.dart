/// The command the shell wrapper calls: the guard file list, or the line for a
/// run of them and the exit code that run should give.
library;

import 'dart:io';

import 'guard_gate.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: guard_gate_main --list TESTDIR | '
        '--line OUTPUT EXITCODE FILE...');
    exit(2);
  }
  switch (args.first) {
    case '--list':
      final dir = Directory(args[1]);
      if (!dir.existsSync()) {
        stderr.writeln('no such directory: ${args[1]}');
        exit(3);
      }
      final names = dir
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((n) => n.endsWith('.dart'));
      stdout.writeln(guardTests(names).join(' '));
    case '--line':
      if (args.length < 3) {
        stderr.writeln('usage: guard_gate_main --line OUTPUT EXITCODE FILE...');
        exit(2);
      }
      final output = File(args[1]).readAsStringSync();
      final code = int.parse(args[2]);
      final result = readGuardResult(
        files: args.skip(3).toList(),
        output: output,
        exitCode: code,
      );
      stdout.writeln(result.line);
      exit(result.ok ? 0 : 1);
    default:
      stderr.writeln('unknown mode ${args.first}');
      exit(2);
  }
}
