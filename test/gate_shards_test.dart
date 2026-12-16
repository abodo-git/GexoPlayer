import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// Which shards a change puts on the hook, driven with planted input.
///
/// The gate's --touched mode closes on a computed set instead of all sixteen
/// shards, so the computation is the guard. A test that only ran by hand would
/// not be one, and the suite never exercises tool/gates.sh itself: this drives
/// the shared shell functions with manifests written here, so the answer is
/// checked rather than trusted.

/// Runs required_shards with a base manifest, a current manifest and a
/// partition, and returns its answer as a space separated string.
String requiredShards({
  required Map<String, String> base,
  required Map<String, String> now,
  required Map<int, List<String>> partition,
  required Directory dir,
}) {
  final partDir = Directory(p.join(dir.path, 'parts'))..createSync();
  partition.forEach((n, files) {
    File(p.join(partDir.path, 'part-$n.txt')).writeAsStringSync('${files.join('\n')}\n');
  });
  File(p.join(dir.path, 'base.txt')).writeAsStringSync(
    base.entries.map((e) => '${e.value} ${e.key}').join('\n'),
  );
  File(p.join(dir.path, 'now.txt')).writeAsStringSync(
    now.entries.map((e) => '${e.value} ${e.key}').join('\n'),
  );
  // Git Bash takes forward slashes and does not take backslashes, and on
  // Windows the temp directory arrives with them. The first version passed
  // C:\... straight through and every case failed there with an empty error
  // from a test that could not even find its own manifest - green here, red on
  // the platform that runs bash this way.
  String posix(String path) => path.replaceAll(r'\', '/');
  // On Windows `bash` on PATH can be the WSL stub in System32, which exits 1
  // with nothing on stderr when no distribution is installed - exactly the
  // silent failure these cases reported. The shell these scripts are written
  // for is Git Bash, so ask for it by name when it is there.
  final shell = Platform.isWindows &&
          File(r'C:\Program Files\Git\bin\bash.exe').existsSync()
      ? r'C:\Program Files\Git\bin\bash.exe'
      : 'bash';
  final r = Process.runSync(shell, [
    '-c',
    '. tool/gate-shards/required.sh; required_shards "\$1" "\$2" "\$3"',
    'sh',
    posix(partDir.path),
    posix(p.join(dir.path, 'base.txt')),
    posix(p.join(dir.path, 'now.txt')),
  ]);
  expect(r.exitCode, 0, reason: 'required_shards failed: ${r.stderr}');
  return (r.stdout as String).trim();
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('gx_shards_'));
  tearDown(() => deleteTestDir(dir));

  test('a changed test file puts its own shard on the hook', () {
    final got = requiredShards(
      base: {'test/a_test.dart': 'h1', 'test/b_test.dart': 'h1'},
      now: {'test/a_test.dart': 'h2', 'test/b_test.dart': 'h1'},
      partition: {
        4: ['test/a_test.dart'],
        16: ['test/b_test.dart'],
      },
      dir: dir,
    );
    expect(got, '4', reason: 'only the shard holding the changed file');
  });

  test('a changed library file puts every shard that imports it', () {
    File('test/imports_it_test.dart').writeAsStringSync(
      "import 'package:gexoplayer/core/thing.dart';\n",
    );
    File('test/does_not_test.dart').writeAsStringSync("import 'dart:io';\n");
    addTearDown(() {
      File('test/imports_it_test.dart').deleteSync();
      File('test/does_not_test.dart').deleteSync();
    });
    final got = requiredShards(
      base: {'lib/core/thing.dart': 'h1'},
      now: {'lib/core/thing.dart': 'h2'},
      partition: {
        4: ['test/does_not_test.dart'],
        16: ['test/imports_it_test.dart'],
      },
      dir: dir,
    );
    expect(got, '16',
        reason: 'the shard whose tests import it, not every shard and not none');
  });

  test('a changed tool puts the shard whose test names it', () {
    File('test/drives_the_tool_test.dart').writeAsStringSync(
      "final script = 'tool/gate-shards/required.sh';\n",
    );
    addTearDown(() => File('test/drives_the_tool_test.dart').deleteSync());
    final got = requiredShards(
      base: {'tool/gate-shards/required.sh': 'h1'},
      now: {'tool/gate-shards/required.sh': 'h2'},
      partition: {
        4: ['test/unrelated_test.dart'],
        16: ['test/drives_the_tool_test.dart'],
      },
      dir: dir,
    );
    expect(got, '16',
        reason: 'a test that names the tool holds it, the same way an import '
            'holds a library file');
  });

  test('a file nothing imports puts no shard on the hook', () {
    final got = requiredShards(
      base: {'tool/gates.sh': 'h1', '.github/workflows/build.yml': 'h1'},
      now: {'tool/gates.sh': 'h2', '.github/workflows/build.yml': 'h2'},
      partition: {
        4: ['test/a_test.dart'],
      },
      dir: dir,
    );
    expect(got, '',
        reason: 'a tool or a workflow holds no test: the gate refuses an empty '
            'set rather than closing on nothing, which is why this answer is '
            'empty and not a shard number');
  });

  test('several changes give the union, in order and without repeats', () {
    final got = requiredShards(
      base: {'test/a_test.dart': 'h1', 'test/b_test.dart': 'h1'},
      now: {'test/a_test.dart': 'h2', 'test/b_test.dart': 'h2'},
      partition: {
        4: ['test/a_test.dart'],
        16: ['test/b_test.dart'],
      },
      dir: dir,
    );
    expect(got, '4 16');
  });

  test('a new file counts as changed, and a deleted one does too', () {
    final added = requiredShards(
      base: {'test/a_test.dart': 'h1'},
      now: {'test/a_test.dart': 'h1', 'test/new_test.dart': 'h9'},
      partition: {
        4: ['test/a_test.dart'],
        16: ['test/new_test.dart'],
      },
      dir: dir,
    );
    expect(added, '16', reason: 'a file that was not in the base is a change');

    final removed = requiredShards(
      base: {'test/a_test.dart': 'h1', 'test/gone_test.dart': 'h1'},
      now: {'test/a_test.dart': 'h1'},
      partition: {
        4: ['test/a_test.dart'],
        16: ['test/gone_test.dart'],
      },
      dir: dir,
    );
    expect(removed, '16', reason: 'a file that is gone is a change too');
  });
}
