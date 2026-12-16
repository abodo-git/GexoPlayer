/// The command the shell calls: the census line for one file, and the exit code
/// the cycle should take from it.
library;

import 'dart:io';

import 'decoder_census.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: decoder_census_main FILE');
    exit(2);
  }
  final f = File(args.first);
  if (!f.existsSync()) {
    stderr.writeln('no such file: ${args.first}');
    exit(3);
  }
  final result = decoderCensus(f.readAsStringSync());
  stdout.writeln(result.line);
  if (!result.ok && result.missing.isNotEmpty) {
    stdout.writeln('  without a reason: lines ${result.missing.join(", ")}');
  }
  exit(result.ok ? 0 : 1);
}
