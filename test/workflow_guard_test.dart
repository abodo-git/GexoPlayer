import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/windows_gate_freshness.dart';
import '../tool/windows_gate_summary.dart';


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
/// So the refusal moved into the workflow itself, and the default is now the
/// other way round. A push to main runs the suite unless its commit says
/// [skip ci]: skipping is the deliberate act, chosen per commit. The old
/// default was "no verification", with [ci run] as a token someone had to
/// remember, and it produced exactly what that shape produces - a push whose
/// guard logged "no [ci run] in the commit: nothing is built, tested or
/// packaged" and exited success, so main moved with no Windows verdict and a
/// green run beside it.
///
/// The exception is a workflow that can publish. Packaging needs the owner's
/// word, so a workflow that builds an artifact proceeds on a push only when
/// the commit says [ci run], and this test holds each workflow's default to
/// what that workflow can actually do.
///
/// This test checks the shape, not the run. It cannot prove GitHub honoured the
/// condition on a given push; that is what the run list is for. It can prove
/// that the condition is still there, on every job, and that the check itself
/// fails on a workflow that lacks it - which is the part that rots silently.
const String marker = '[ci run]';

/// The token that skips a suite run on a push, chosen per commit.
const String skipMarker = '[skip ci]';

/// Steps that would put a build, an archive or a release somewhere, read from
/// live lines only: a commented-out step publishes nothing.
const List<String> publishTokens = [
  'upload-artifact',
  'flutter build',
  'Compress-Archive',
  'gh release',
  'softprops/action-gh-release',
];

/// Whether [text] can publish something when it runs.
bool publishes(String text) {
  for (final l in text.split('\n')) {
    if (l.trimLeft().startsWith('#')) continue;
    for (final t in publishTokens) {
      if (l.contains(t)) return true;
    }
  }
  return false;
}

/// The workflows that run on a push, by file name.
List<String> pushTriggeredWorkflows(Map<String, String> files) => files.entries
    .where((e) => _block(e.value, 'on').any((l) => l.trim() == 'push:'))
    .map((e) => e.key)
    .toList();

/// Problems with [files] (file name to text). Empty means every push-triggered
/// workflow is guarded, every job needs the guard, and each guard's default
/// matches what the workflow does: the suite runs on a push unless the commit
/// says [skip ci], and a workflow that can publish runs only on [ci run].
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
    final optIn = guard.contains(marker);
    final defaultOn = guard.contains(skipMarker);
    if (!optIn && !defaultOn) {
      out.add('$name: the guard looks for neither $marker nor $skipMarker, so '
          'a push starts it whatever the commit says');
    }
    if (optIn && defaultOn) {
      out.add('$name: the guard looks for both $marker and $skipMarker, so its '
          'default is not one thing');
    }
    if (publishes(text) && !optIn) {
      out.add('$name can publish, so a push must not run it without $marker: '
          'packaging needs the owner\'s word');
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

/// Problems with a candidate windows-gate.yml. Empty means it runs the suite,
/// daily, and cannot publish anything.
///
/// Comments are stripped first: a check that reads the raw text passes on a
/// line someone commented out, and that is the failure mode this whole file
/// exists to catch elsewhere.
List<String> windowsGateProblems(String text) {
  final out = <String>[];
  final live = [
    for (final l in text.split('\n'))
      if (!l.trimLeft().startsWith('#')) l,
  ];
  final body = live.join('\n');
  final runsSuite = live.any((l) =>
      l.trimLeft().startsWith('- run:') && l.contains('flutter test')) ||
      RegExp(r'^\s*run:\s*\|?[\s\S]*?flutter test', multiLine: true)
          .hasMatch(body);
  if (!runsSuite) {
    out.add('no step runs the suite: flutter test is not on a live line');
  }
  if (!live.any((l) => l.contains('flutter analyze'))) {
    out.add('no step analyzes: the Windows verdict would cover the tests and '
        'not the analyzer, which is half of what the local gate measures');
  }
  if (!live.any((l) => l.contains('tool/windows_gate_summary.dart'))) {
    out.add('no step records the verdict: the summary tool is what makes a run '
        'that measured nothing fail, and without it a green job says nothing');
  }
  if (!body.contains('schedule:')) {
    out.add('no daily schedule');
  }
  if (!RegExp(r"- cron:\s*'").hasMatch(body)) {
    out.add('the schedule has no cron');
  }
  if (body.contains('continue-on-error')) {
    out.add('a step can continue-on-error, so a red suite would not fail the '
        'job');
  }
  for (final forbidden in [
    'upload-artifact',
    'flutter build',
    'Compress-Archive',
    'gh release',
    'softprops/action-gh-release',
  ]) {
    if (body.contains(forbidden)) {
      out.add('it publishes: $forbidden');
    }
  }
  return out;
}

void main() {
  test('Windows summary reads counters only from terminal reporter lines', () {
    final passing = [
      '00:01 +1: scan complete',
      'diagnostic file: media-2026+300.flac',
      '00:02 +2: All tests passed!',
      'cleanup file: sample-123+87.flac',
    ].join('\r\n');
    expect(readGateResult(passing), (
      passed: 2,
      failed: 0,
      skipped: 0,
      status: 'All tests passed!',
    ));
    expect(readGateResult('123:04 +7 ~2 -1: Some tests failed.\n'), (
      passed: 7,
      failed: 1,
      skipped: 2,
      status: 'Some tests failed.',
    ));
    expect(readGateResult('00:01 +0 ~3: All tests skipped.\n'), (
      passed: 0,
      failed: 0,
      skipped: 3,
      status: 'All tests skipped.',
    ));
    expect(readGateResult('No tests ran.\r\n'), (
      passed: 0,
      failed: 0,
      skipped: 0,
      status: 'No tests ran.',
    ));
    expect(readGateResult('00:02 +2: loading another test\r\n'), isNull);
    expect(readGateResult(''), isNull);
  });

  test('a run that measured nothing is not a verdict', () {
    // Two states wear a green colour without being one, and both are read
    // here: a report that never arrived, and a run that completed no test.
    expect(gateProblem(null), isNotNull);
    expect(
      gateProblem((
        passed: 0,
        failed: 0,
        skipped: 0,
        status: 'No tests ran.',
      )),
      isNotNull,
    );
    expect(
      gateProblem((
        passed: 0,
        failed: 0,
        skipped: 3,
        status: 'All tests skipped.',
      )),
      isNotNull,
      reason: 'a suite that skipped every test measured nothing either',
    );
    expect(
      gateProblem((
        passed: 7,
        failed: 1,
        skipped: 0,
        status: 'Some tests failed.',
      )),
      isNotNull,
    );
    expect(
      gateProblem((
        passed: 1628,
        failed: 0,
        skipped: 2,
        status: 'All tests passed!',
      )),
      isNull,
      reason: 'a real pass is the one state with no problem',
    );
  });

  test('the exit code the job is coloured by is the verdict', () {
    expect(gateExitCode(null), isNot(0), reason: 'no report is not a pass');
    expect(
      gateExitCode((
        passed: 0,
        failed: 0,
        skipped: 0,
        status: 'No tests ran.',
      )),
      isNot(0),
      reason: 'measuring nothing is not a pass',
    );
    expect(
      gateExitCode((
        passed: 7,
        failed: 1,
        skipped: 0,
        status: 'Some tests failed.',
      )),
      isNot(0),
    );
    expect(
      gateExitCode((
        passed: 1628,
        failed: 0,
        skipped: 2,
        status: 'All tests passed!',
      )),
      0,
      reason: 'a real pass is the one state that exits zero',
    );
  });

  test('freshness reads the schedule and the head, not just a timestamp', () {
    final now = DateTime.utc(2026, 12, 16, 9);
    Map<String, dynamic> run({
      required int id,
      required String event,
      required String created,
      required String sha,
      String conclusion = 'success',
    }) => {
      'id': id,
      'event': event,
      'created_at': created,
      'head_sha': sha,
      'conclusion': conclusion,
      'status': 'completed',
    };

    // A push run on the current head is not the schedule. It is the exact shape
    // that would let a gate look fresh while the schedule had stopped.
    final pushOnly = gateFreshness(
      [
        run(
          id: 1,
          event: 'push',
          created: '2026-12-16T08:30:00Z',
          sha: 'aaaaaaaa11111111',
        ),
      ],
      head: 'aaaaaaaa11111111',
      now: now,
    );
    expect(pushOnly.stale, isTrue);
    expect(pushOnly.line, contains('none on record'));

    final fresh = gateFreshness(
      [
        run(
          id: 2,
          event: 'schedule',
          created: '2026-12-16T03:17:00Z',
          sha: 'aaaaaaaa11111111',
        ),
      ],
      head: 'aaaaaaaa11111111',
      now: now,
    );
    expect(fresh.stale, isFalse);
    expect(fresh.line, contains('2 '));
    expect(fresh.line, contains('on current main'));

    // The newest scheduled run wins, and an old head is said out loud.
    final oldHead = gateFreshness(
      [
        run(
          id: 3,
          event: 'schedule',
          created: '2026-12-14T03:17:00Z',
          sha: 'bbbbbbbb22222222',
        ),
        run(
          id: 4,
          event: 'schedule',
          created: '2026-12-15T03:17:00Z',
          sha: 'bbbbbbbb22222222',
          conclusion: 'failure',
        ),
      ],
      head: 'aaaaaaaa11111111',
      now: now,
    );
    expect(oldHead.line, contains('4'));
    expect(oldHead.line, contains('failure'));
    expect(oldHead.line, contains('not current main'));

    final stopped = gateFreshness(
      [
        run(
          id: 5,
          event: 'schedule',
          created: '2026-12-13T03:17:00Z',
          sha: 'aaaaaaaa11111111',
        ),
      ],
      head: 'aaaaaaaa11111111',
      now: now,
    );
    expect(stopped.stale, isTrue, reason: 'past 36 hours the schedule stopped');
  });

  test('the push and the run it needs are one command', () {
    // Ordinary pushes carry [skip ci], so a commit on main has no CI status of
    // its own. Main is green because a run was dispatched afterwards, and that
    // is a green that depends on remembering the second half. The script does
    // both, and this holds it to that: the push, the dispatch of the same
    // workflow, and the head taken from git rather than assumed.
    final script = File('tool/push_and_verify.sh');
    expect(script.existsSync(), isTrue,
        reason: 'the push-and-verify script is what keeps main measured');
    final body = script.readAsStringSync();
    expect(body, contains('HEAD:refs/heads/main'),
        reason: 'it pushes the head it reports');
    expect(body, contains('push "https://github.com/\$repo.git"'),
        reason: 'the URL is written out: a remote with an empty password in '
            'it never asks git for the token');
    expect(body, contains('/actions/workflows/'), reason: 'it dispatches');
    expect(body, contains('windows-gate.yml'),
        reason: 'it dispatches the workflow this guard reads');
    expect(body, contains('sha=\$(git rev-parse HEAD)'),
        reason: 'the run it reports is the head it pushed, not a name');
    expect(body, contains('select(.head_sha == \$sha)'),
        reason: 'it refuses a run on another head');
    expect(body, isNot(contains('ghp_')),
        reason: 'the token comes from the environment, never the file');
  });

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

  test('a workflow that can publish is not run by a push by default', () {
    // The rule that keeps the owner's boundary: a push runs the suite, not a
    // build. Planted control, so the rule is known to bite - the same guard
    // shape as windows-gate.yml, on a file that uploads an artifact.
    const publishesOnPush = '''
on:
  push:
    branches: [main]
jobs:
  guard:
    runs-on: ubuntu-latest
    outputs:
      proceed: \${{ steps.decide.outputs.proceed }}
    steps:
      - id: decide
        run: |
          if [ "\$EVENT" = "workflow_dispatch" ]; then echo "proceed=true" >> "\$GITHUB_OUTPUT"; fi
          if printf '%s' "\$MESSAGE" | grep -qF '[skip ci]'; then echo "proceed=false" >> "\$GITHUB_OUTPUT"; fi
  pack:
    needs: guard
    if: needs.guard.outputs.proceed == 'true'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/upload-artifact@v4
''';
    final problems = workflowProblems(const {'c.yml': publishesOnPush});
    expect(problems.any((p) => p.contains('can publish')), isTrue,
        reason: problems.join('; '));

    // And the same file with the opt-in guard is accepted, so the rule is
    // about the marker and not about the upload step.
    final optIn = publishesOnPush.replaceAll('[skip ci]', '[ci run]');
    expect(workflowProblems({'c.yml': optIn}), isEmpty,
        reason: workflowProblems({'c.yml': optIn}).join('; '));
  });

  test('the daily Windows gate runs the suite and publishes nothing', () {
    // The owner's rule is that nothing is built without his word. This job is
    // the one place in the repo that runs the suite somewhere other than the
    // box that wrote it, so it has to stay a test run: no artifact, no build,
    // no archive, no release. Written as a guard because the next person who
    // wants "just a zip from CI" will find this file first.
    final text = File('.github/workflows/windows-gate.yml').readAsStringSync();
    expect(windowsGateProblems(text), isEmpty,
        reason: windowsGateProblems(text).join('; '));
  });

  /// The file list the release step attaches, as written under `files:` in
  /// build.yml. Returns the globs, one per line, in order.
  List<String> releaseFileGlobs(String text) {
    final lines = text.split('\n');
    final start = lines.indexWhere((l) => l.trim() == 'files: |');
    if (start < 0) return const [];
    final out = <String>[];
    for (var i = start + 1; i < lines.length; i++) {
      final l = lines[i];
      if (l.trim().isEmpty) continue;
      if (!l.startsWith('            ')) break;
      out.add(l.trim());
    }
    return out;
  }

  test('a release attaches the Windows files and one named phone app', () {
    // v0.42.0 shipped four debug-signed Android files on a release whose own
    // notes said Android was out, because this list globbed every apk and aab
    // the build produced. One file is attached now - the arm64 build, renamed
    // to say what it is - so a person can see the phone app without the release
    // filling up with the other ABIs and the bundle.
    final text = File('.github/workflows/build.yml').readAsStringSync();
    final globs = releaseFileGlobs(text);
    expect(globs, isNotEmpty,
        reason: 'no files: list found in build.yml, so this test proves nothing');
    expect(globs, contains('dist/**/*.zip'));
    expect(globs, contains('dist/**/*.exe'));
    final android = [for (final g in globs) if (g.endsWith('.apk') || g.endsWith('.aab')) g];
    expect(android, ['dist/GexoPlayer-android-*-arm64.apk'],
        reason: 'the release should carry one named arm64 apk and no other '
            'Android file, found: $android');

    // The scan has to catch the shape it exists for: the list this release had.
    const planted = """
      - uses: softprops/action-gh-release@v2
        with:
          files: |
            dist/**/*.zip
            dist/**/*.exe
            dist/**/*.apk
            dist/**/*.aab
""";
    final caught = releaseFileGlobs(planted);
    expect(caught.where((g) => g.endsWith('.apk') || g.endsWith('.aab')),
        isNotEmpty,
        reason: 'the planted list is the shape the guard refuses');
  });

  test('the gate check fails on a workflow that only mentions the suite', () {
    // A guard that greps the file for "flutter test" passes on a line that is
    // commented out, which is the shape of every check that measured the text
    // instead of the thing. The planted controls are a commented run line, a
    // gate that would not fail the job, and an archive step.
    const commented = '''
on:
  schedule:
    - cron: '17 3 * * *'
jobs:
  suite:
    runs-on: windows-latest
    steps:
      # - run: flutter test
      - run: echo skipped
''';
    expect(windowsGateProblems(commented).any((p) => p.contains('no step runs')),
        isTrue, reason: windowsGateProblems(commented).join('; '));

    const lenient = '''
on:
  schedule:
    - cron: '17 3 * * *'
jobs:
  suite:
    runs-on: windows-latest
    steps:
      - run: flutter test
        continue-on-error: true
''';
    const noSummary = '''
on:
  schedule:
    - cron: '17 3 * * *'
jobs:
  suite:
    runs-on: windows-latest
    steps:
      - run: flutter analyze --no-fatal-infos
      - run: flutter test
''';
    expect(
        windowsGateProblems(noSummary)
            .any((p) => p.contains('no step records the verdict')),
        isTrue,
        reason: windowsGateProblems(noSummary).join('; '));

    const noAnalyze = '''
on:
  schedule:
    - cron: '17 3 * * *'
jobs:
  suite:
    runs-on: windows-latest
    steps:
      - run: flutter test
''';
    expect(
        windowsGateProblems(noAnalyze).any((p) => p.contains('no step analyzes')),
        isTrue,
        reason: windowsGateProblems(noAnalyze).join('; '));

    expect(
        windowsGateProblems(lenient).any((p) => p.contains('continue-on-error')),
        isTrue,
        reason: windowsGateProblems(lenient).join('; '));

    const packaging = '''
on:
  schedule:
    - cron: '17 3 * * *'
jobs:
  suite:
    runs-on: windows-latest
    steps:
      - run: flutter test
      - uses: actions/upload-artifact@v4
''';
    expect(
        windowsGateProblems(packaging).any((p) => p.contains('upload-artifact')),
        isTrue,
        reason: windowsGateProblems(packaging).join('; '));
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
