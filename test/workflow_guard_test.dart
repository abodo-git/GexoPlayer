import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A guard that lives on the machine that pushed is not a guard.
///
/// The pre-push hook refuses a commit that would start a build, and it was
/// written because the rule is that nothing is built without the owner's word.
/// But a hook runs where the push was made, so every other route around it - an
/// explicit URL, a second clone, a button on the web - started the workflow
/// anyway. That is not a hypothetical: a revert was pushed through the URL form,
/// its message said nothing about CI, and a real Build & Package run started and
/// had to be cancelled a minute later. The same shape as the aggregate that
/// cannot see a missing record: a check that only covers the road you took.
///
/// So the refusal moved into the workflow itself. On a push the workflow
/// proceeds only when the pushed commit says [ci run]; a manual run proceeds,
/// because a person pressed it. Every other job needs the guard's answer, so
/// nothing in the file can start without it.
///
/// This test checks the shape, not the run. It cannot prove GitHub honoured the
/// condition on a given push; that is what the run list is for. It can prove
/// that the condition is still there, on every job, and that the check itself
/// fails on a workflow that lacks it - which is the part that rots silently.
const String marker = '[ci run]';

/// The workflows that run on a push, by file name.
List<String> pushTriggeredWorkflows(Map<String, String> files) => files.entries
    .where((e) => _block(e.value, 'on').any((l) => l.trim() == 'push:'))
    .map((e) => e.key)
    .toList();

/// Problems with [files] (file name to text). Empty means every push-triggered
/// workflow refuses to run itself unless a person or a commit asked for it.
List<String> workflowProblems(Map<String, String> files) {
  final out = <String>[];
  for (final name in pushTriggeredWorkflows(files)) {
    final text = files[name]!;
    final jobs = _jobBlocks(text);
    final guard = jobs['guard'];
    if (guard == null) {
      out.add('$name runs on a push and has no guard job');
      continue;
    }
    if (!guard.contains(marker)) {
      out.add('$name: the guard does not look for $marker');
    }
    if (!guard.contains('workflow_dispatch')) {
      out.add('$name: the guard does not let a manual run through');
    }
    if (!guard.contains('proceed')) {
      out.add('$name: the guard publishes no decision for the other jobs');
    }
    jobs.forEach((job, body) {
      if (job == 'guard') return;
      if (!RegExp(r'needs:\s*(\[[^\]]*\bguard\b|guard\b)').hasMatch(body)) {
        out.add('$name: job $job does not need the guard');
      }
      if (!body.contains('needs.guard.outputs.proceed')) {
        out.add('$name: job $job does not check the guard\'s decision');
      }
    });
  }
  return out;
}

/// The lines of the top-level [key] block, without the key line itself.
List<String> _block(String text, String key) {
  final lines = text.split('\n');
  final at = lines.indexWhere((l) => l == '$key:');
  if (at < 0) return const [];
  final out = <String>[];
  for (var i = at + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.isNotEmpty && !l.startsWith(' ') && !l.startsWith('#')) break;
    out.add(l);
  }
  return out;
}

/// Each job under `jobs:`, by name, as its own body text.
Map<String, String> _jobBlocks(String text) {
  final lines = text.split('\n');
  final at = lines.indexWhere((l) => l == 'jobs:');
  if (at < 0) return const {};
  final out = <String, String>{};
  String? current;
  final buf = <String>[];
  void flush() {
    final name = current;
    if (name != null) out[name] = buf.join('\n');
    buf.clear();
  }

  for (var i = at + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.isNotEmpty && !l.startsWith(' ')) break;
    final m = RegExp(r'^  ([A-Za-z0-9_-]+):\s*$').firstMatch(l);
    if (m != null) {
      flush();
      current = m.group(1);
      continue;
    }
    buf.add(l);
  }
  flush();
  return out;
}

void main() {
  test('every workflow that runs on a push refuses to run itself', () {
    final dir = Directory('.github/workflows');
    expect(dir.existsSync(), isTrue, reason: 'run this from the package root');
    final files = <String, String>{
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.yml'))
          f.uri.pathSegments.last: f.readAsStringSync(),
    };
    expect(files, isNotEmpty);
    expect(pushTriggeredWorkflows(files), isNotEmpty,
        reason: 'if no workflow runs on a push, this test proves nothing and '
            'should be deleted rather than left green');
    expect(workflowProblems(files), isEmpty);
  });

  test('the check fails on a workflow that lacks the guard', () {
    // A planted control: the same function on a file shaped like build.yml was
    // before the guard, and on one where a single job forgot to need it.
    const withoutGuard = '''
on:
  push:
    branches: [main]
jobs:
  test:
    runs-on: ubuntu-latest
''';
    const guardNoJob = '''
on:
  push:
    branches: [main]
jobs:
  guard:
    runs-on: ubuntu-latest
    outputs:
      proceed: \${{ steps.decide.outputs.proceed }}
    steps:
      - run: echo "\$EVENT" | grep -qF '$marker'
  test:
    runs-on: ubuntu-latest
''';
    expect(workflowProblems(const {'a.yml': withoutGuard}),
        contains('a.yml runs on a push and has no guard job'));
    final problems = workflowProblems(const {'b.yml': guardNoJob});
    expect(problems.any((p) => p.contains('job test does not need the guard')),
        isTrue, reason: problems.join('; '));
  });

  test('the daily Windows gate runs the suite and publishes nothing', () {
    // The owner's rule is that nothing is built without his word. This job is
    // the one place in the repo that runs the suite somewhere other than the
    // box that wrote it, so it has to stay a test run: no artifact, no build,
    // no archive, no release. Written as a guard because the next person who
    // wants "just a zip from CI" will find this file first.
    final text = File('.github/workflows/windows-gate.yml').readAsStringSync();
    expect(text, contains('flutter test'),
        reason: 'the gate runs the suite; that is the whole job');
    expect(text, contains('schedule:'),
        reason: 'a gate that only runs when someone remembers is not a daily '
            'gate');
    for (final forbidden in [
      'upload-artifact',
      'flutter build',
      'Compress-Archive',
      'gh release',
      'softprops/action-gh-release',
      'flutter build apk',
    ]) {
      expect(text.contains(forbidden), isFalse,
          reason: 'the Windows gate must publish nothing, and it mentions '
              '"$forbidden"');
    }
  });

  test('a workflow that only runs when a person presses it needs no guard', () {
    const manualOnly = '''
on:
  workflow_dispatch:
jobs:
  probe:
    runs-on: ubuntu-latest
''';
    expect(workflowProblems(const {'c.yml': manualOnly}), isEmpty);
  });
}
