import 'package:flutter_test/flutter_test.dart';

import '../tool/gate_shards.dart';

/// Which shards a change puts on the hook, driven in process with planted
/// input. No shell is spawned: the mapping is a function over data, so the
/// cases measure the logic and nothing about the platform's bash.
Set<int> run({
  required Map<String, String> base,
  required Map<String, String> now,
  required Map<int, List<String>> partition,
  Map<String, String> tests = const {},
}) =>
    requiredShards(
      base: base,
      current: now,
      partition: partition,
      readTest: (p) => tests[p],
    );

void main() {
  test('a changed test file puts its own shard on the hook', () {
    expect(
      run(
        base: {'test/a_test.dart': 'h1', 'test/b_test.dart': 'h1'},
        now: {'test/a_test.dart': 'h2', 'test/b_test.dart': 'h1'},
        partition: {4: ['test/a_test.dart'], 16: ['test/b_test.dart']},
      ),
      {4},
    );
  });

  test('a changed library file puts every shard that imports it', () {
    expect(
      run(
        base: {'lib/core/thing.dart': 'h1'},
        now: {'lib/core/thing.dart': 'h2'},
        partition: {
          4: ['test/does_not_test.dart'],
          16: ['test/imports_it_test.dart'],
        },
        tests: {
          'test/imports_it_test.dart':
              "import 'package:gexoplayer/core/thing.dart';",
          'test/does_not_test.dart': "import 'dart:io';",
        },
      ),
      {16},
    );
  });

  test('a changed tool puts the shard whose test names it', () {
    expect(
      run(
        base: {'tool/gate_shards.dart': 'h1'},
        now: {'tool/gate_shards.dart': 'h2'},
        partition: {4: ['test/x_test.dart'], 16: ['test/y_test.dart']},
        tests: {'test/y_test.dart': "import '../tool/gate_shards.dart';"
            " // tool/gate_shards.dart"},
      ),
      {16},
    );
  });

  test('a file nothing names puts no shard on the hook', () {
    expect(
      run(
        base: {'tool/gates.sh': 'h1'},
        now: {'tool/gates.sh': 'h2'},
        partition: {4: ['test/a_test.dart']},
        tests: {'test/a_test.dart': 'void main() {}'},
      ),
      isEmpty,
    );
  });

  test('several changes give the union', () {
    expect(
      run(
        base: {'test/a_test.dart': 'h1', 'test/b_test.dart': 'h1'},
        now: {'test/a_test.dart': 'h2', 'test/b_test.dart': 'h2'},
        partition: {4: ['test/a_test.dart'], 16: ['test/b_test.dart']},
      ),
      {4, 16},
    );
  });

  test('a new file counts as changed, and a deleted one does too', () {
    expect(
      run(
        base: {'test/a_test.dart': 'h1'},
        now: {'test/a_test.dart': 'h1', 'test/new_test.dart': 'h9'},
        partition: {4: ['test/a_test.dart'], 16: ['test/new_test.dart']},
      ),
      {16},
    );
    expect(
      run(
        base: {'test/a_test.dart': 'h1', 'test/gone_test.dart': 'h1'},
        now: {'test/a_test.dart': 'h1'},
        partition: {4: ['test/a_test.dart'], 16: ['test/gone_test.dart']},
      ),
      {16},
    );
  });

  test('documentation only is its own answer', () {
    expect(docsOnly({'docs/a.md': 'h1'}, {'docs/a.md': 'h2'}), isTrue);
    expect(
      docsOnly({'docs/a.md': 'h1', 'x.dart': 'h1'},
          {'docs/a.md': 'h2', 'x.dart': 'h2'}),
      isFalse,
    );
    expect(docsOnly({'docs/a.md': 'h1'}, {'docs/a.md': 'h1'}), isFalse,
        reason: 'no change is not a documentation change');
  });

  test('a manifest line is hash then path, and the path may hold spaces', () {
    expect(parseManifest('abc lib/a b.dart\n\nd1 x.md\n'),
        {'lib/a b.dart': 'abc', 'x.md': 'd1'});
  });
}
