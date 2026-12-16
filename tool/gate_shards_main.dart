/// The command the shell wrapper calls: read two manifests and a partition,
/// print the shard numbers on one line, or "docs" when nothing but markdown
/// changed.
library;

import 'dart:io';

import 'gate_shards.dart';

void main(List<String> args) {
  final base = <String, String>{};
  final current = <String, String>{};
  final parts = <int, List<String>>{};
  String? basePath, nowPath, partDir;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--base':
        basePath = args[++i];
      case '--now':
        nowPath = args[++i];
      case '--parts':
        partDir = args[++i];
    }
  }
  if (basePath == null || nowPath == null || partDir == null) {
    stderr.writeln('usage: gate_shards_main --base F --now F --parts DIR');
    exit(2);
  }
  if (!File(basePath).existsSync()) exit(3);
  base.addAll(parseManifest(File(basePath).readAsStringSync()));
  current.addAll(parseManifest(File(nowPath).readAsStringSync()));
  for (final f in Directory(partDir).listSync()) {
    final name = f.uri.pathSegments.last;
    final m = RegExp(r'^part-(\d+)\.txt$').firstMatch(name);
    if (m == null) continue;
    final tests = (f as File)
        .readAsLinesSync()
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    parts[int.parse(m.group(1)!)] = tests;
  }
  final required = requiredShards(
    base: base,
    current: current,
    partition: parts,
    readTest: (p) => File(p).existsSync() ? File(p).readAsStringSync() : null,
  );
  if (required.isEmpty) {
    if (docsOnly(base, current)) {
      stdout.writeln('docs');
    } else {
      stdout.writeln('');
    }
    return;
  }
  final sorted = required.toList()..sort();
  stdout.writeln(sorted.join(' '));
}
