import 'dart:convert';
import 'dart:io';

/// The last way the Windows gate can lie is not a wrong verdict: it is that it
/// stopped running and nobody noticed. A gate that is not running looks exactly
/// like a gate that is passing, and GitHub stops scheduled workflows on its own
/// (a repository with no activity for sixty days) without telling anyone.
///
/// This reads the run list and answers one question: when did the *schedule*
/// last produce a completed run, on which head, with what verdict. The event is
/// read, not assumed - a push run that happened to run the same job is not the
/// schedule - and the head is read too, because a scheduled run on an old head
/// is a verdict about a tree that is no longer the one being edited.
({String line, bool stale}) gateFreshness(
  List<dynamic> runs, {
  String? head,
  Duration limit = const Duration(hours: 36),
  DateTime? now,
}) {
  DateTime? at;
  Map<String, dynamic>? latest;
  for (final run in runs) {
    if (run is! Map) continue;
    if (run['event'] != 'schedule') continue;
    final created = DateTime.tryParse('${run['created_at']}');
    if (created == null) continue;
    if (at == null || created.isAfter(at)) {
      at = created;
      latest = Map<String, dynamic>.from(run);
    }
  }
  if (latest == null) {
    return (
      line: 'last scheduled Windows run: none on record',
      stale: true,
    );
  }
  final age = (now ?? DateTime.now().toUtc()).difference(at!.toUtc());
  final hours = age.inMinutes / 60;
  final sha = '${latest['head_sha'] ?? ''}';
  final short = sha.length >= 8 ? sha.substring(0, 8) : sha;
  final verdict = '${latest['conclusion'] ?? latest['status'] ?? 'unknown'}';
  var where = '';
  if (head != null && head.isNotEmpty) {
    final mine = head.length >= 8 ? head.substring(0, 8) : head;
    where = sha == head ? ' on current main' : ' on $short, not current main ($mine)';
  } else {
    where = ' on $short';
  }
  return (
    line: 'last scheduled Windows run: ${latest['id']} '
        '${at.toIso8601String()} '
        '(${hours.toStringAsFixed(1)}h ago) $verdict$where',
    stale: age > limit,
  );
}

void main(List<String> args) {
  String? path;
  String? head;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--head' && i + 1 < args.length) {
      head = args[++i];
    } else {
      path = args[i];
    }
  }
  if (path == null) {
    stderr.writeln('usage: dart tool/windows_gate_freshness.dart RUNS.json '
        '[--head SHA]');
    exitCode = 2;
    return;
  }
  final file = File(path);
  if (!file.existsSync()) {
    stdout.writeln('- last scheduled Windows run: unreadable (no run list)');
    stderr.writeln('STALE: the run list could not be read');
    exitCode = 1;
    return;
  }
  final decoded = jsonDecode(file.readAsStringSync());
  final runs = decoded is Map ? (decoded['workflow_runs'] ?? const []) : decoded;
  final result = gateFreshness(
    runs is List ? runs : const [],
    head: head,
  );
  stdout.writeln('- ${result.line}');
  if (result.stale) {
    stderr.writeln('STALE: no scheduled run inside the freshness window');
    exitCode = 1;
  }
}
