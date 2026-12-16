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
      final sources = <String, String>{};
      for (final e in dir.listSync()) {
        final name = e.uri.pathSegments.last;
        if (!name.endsWith('.dart')) continue;
        // The top of the file is where a marker lives; reading the whole of
        // every test file to find one line would be work for nothing.
        final text = (e as File).readAsLinesSync();
        sources[name] = text.take(12).join('\n');
      }
      stdout.writeln(guardTests(sources).join(' '));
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
