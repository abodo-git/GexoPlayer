// gate: guard
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';


/// Every file path a comment names has to exist.
///
/// Twice in one night a comment promised something the tree did not have: a
/// floor documented as "see window_mode_test", with no such test and nothing
/// reading the floor, and a frames workflow four comments called "measured on
/// CI" that only fired when something under frames/ changed, so nothing since
/// 06b24bb was measured at all. Both read as done. This walks the comments and
/// checks the paths, so the next one fails at commit time.
///
/// What it does not check: whether the named test asserts what the comment
/// says it asserts. That needs a reader; this only proves the file is there.
void main() {
  group('a path named in a comment', () {
    test('is reported when the file does not exist', () {
      // The control: a comment naming a file that is not in the tree.
      final missing = missingRefs(
        {
          'lib/example.dart':
              '// see test/does_not_exist_test.dart for the reason\n'
              'void main() {}\n',
        },
        (p) => false,
        const [],
      );
      expect(missing, hasLength(1));
      expect(missing.single, contains('test/does_not_exist_test.dart'));
      expect(missing.single, contains('lib/example.dart:1'));
    });

    test('is accepted when it resolves, from the root or from a folder', () {
      final missing = missingRefs(
        {
          'docs/notes.md': 'The player lives in lib/core/state.dart and\n'
              'the workflow in .github/workflows/build.yml, and\n'
              'window_mode_test.dart covers the floors.\n',
        },
        (p) => const {
          'lib/core/state.dart',
          '.github/workflows/build.yml',
          'test/window_mode_test.dart',
        }.contains(p),
        const ['window_mode_test.dart'],
      );
      expect(missing, isEmpty);
    });

    test('is not a path claim when it is a URL', () {
      // The shape that made main red: a README linking the workflow that runs
      // the build. Its path is a URL, not a file the tree should hold.
      final missing = missingRefs(
        {
          'README.md': 'The macOS build runs in\n'
              'https://github.com/abodo-git/GexoPlayer/actions/workflows/'
              'macos-build.yml and lib/core/state.dart is the player.\n',
        },
        (p) => p == 'lib/core/state.dart',
        const [],
      );
      expect(missing, isEmpty);
      // And the same line with a real path that is missing still reports.
      final still = missingRefs(
        {'README.md': 'See https://example.com/x/workflow.yml and\n'
            'lib/core/missing.dart for the reason.\n'},
        (p) => p == 'lib/core/state.dart',
        const [],
      );
      expect(still.single, contains('lib/core/missing.dart'));
    });

    test('is not a path claim when it is a bare runtime file name', () {
      // The queue is a file the app writes beside the user's data. A comment
      // naming it is precise documentation, not a promise about the tree, and
      // the first version of this test punished the precision instead of the
      // vagueness that replaced it.
      final missing = missingRefs(
        {
          'lib/example.dart':
              '// writeAtomic writes gexoplayer_queue.json.tmp and renames it\n'
              '// over the queue.\n'
              'void main() {}\n',
        },
        (p) => false,
        const [],
      );
      expect(missing, isEmpty);
    });

    test('is allowed when the line says it is a runtime file', () {
      final missing = missingRefs(
        {
          'docs/notes.md': 'It is written to build/GexoPlayer.exe, a runtime '
              'file the build makes.\n',
        },
        (p) => false,
        const [],
      );
      expect(missing, isEmpty);
    });

    test('still catches a bare source file that is not in the tree', () {
      final missing = missingRefs(
        {'lib/example.dart': '// window_mode_test.dart covers the floors.\n'},
        (p) => false,
        const [],
      );
      expect(missing, hasLength(1),
          reason: 'a bare test name is still a claim about the tree');
    });

    test('is ignored outside a comment', () {
      final missing = missingRefs(
        {'lib/example.dart': "const s = 'test/not_a_comment_test.dart';\n"},
        (p) => false,
        const [],
      );
      expect(missing, isEmpty);
    });
  });

  test('unread members are reported, not enforced', () {
    expect(Directory('lib').existsSync(), isTrue);
    reportUnreadMembers();
  });

  test('every path named in a comment exists', () {
    final files = <String, String>{};
    for (final root in ['lib', 'test', 'frames', 'docs']) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      for (final e in dir.listSync(recursive: true)) {
        if (e is! File) continue;
        if (!e.path.endsWith('.dart') && !e.path.endsWith('.md')) continue;
        files[e.path] = e.readAsStringSync();
      }
    }
    if (File('README.md').existsSync()) {
      files['README.md'] = File('README.md').readAsStringSync();
    }

    // Every file name in the tree, so a bare test file name can be found
    // wherever it lives.
    final names = <String>{};
    for (final e in Directory('.').listSync(recursive: true)) {
      if (e is File) names.add(e.uri.pathSegments.last);
    }

    final missing = missingRefs(
      files,
      (p) => File(p).existsSync(),
      names,
    );
    expect(
      missing,
      isEmpty,
      reason: 'a comment names a file the tree does not have:\n'
          '${missing.join("\n")}\n'
          'Fix the path, or say on that line that the file is gone and why.',
    );
  });
}

/// Members declared in lib/ whose name occurs once in the whole repo: either
/// dead or about to be. Reported, not enforced - a framework override looks
/// exactly the same, and a member kept for a caller outside this repo cannot
/// be told apart by name alone. window_mode.dart's minimumSize was on this
/// list before it was applied; nothing printed it then, so nothing noticed.
void reportUnreadMembers() {
  final libFiles = <File>[];
  for (final e in Directory('lib').listSync(recursive: true)) {
    if (e is File && e.path.endsWith('.dart')) libFiles.add(e);
  }
  final sources = <String, String>{
    for (final f in libFiles) f.path: f.readAsStringSync(),
  };
  var all = '';
  for (final e in Directory('.').listSync(recursive: true)) {
    if (e is File && e.path.endsWith('.dart')) {
      all += '${e.readAsStringSync()}\n';
    }
  }
  final decl = RegExp(
    r'^\s*(?:static\s+)?(?:final\s+|const\s+|late\s+)?'
    r'(?:Future<[^>]*>|void|bool|int|double|String|Size|Widget|Offset|Duration'
    r'|List<[^>]*>|[A-Z][A-Za-z0-9_<>?,\s]*)\s+(?:get\s+)?'
    r'([a-z][A-Za-z0-9_]{2,})\s*(?:\(|=>|=|;)',
    multiLine: true,
  );
  final found = <String, List<String>>{};
  sources.forEach((path, text) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final m = decl.firstMatch(lines[i]);
      if (m == null) continue;
      if (i > 0 && lines[i - 1].contains('@override')) continue;
      found.putIfAbsent(m.group(1)!, () => []).add('$path:${i + 1}');
    }
  });
  final unread = <String>[];
  found.forEach((name, where) {
    if (where.length != 1) return;
    final uses = RegExp(r'\b' + RegExp.escape(name) + r'\b').allMatches(all).length;
    if (uses == 1) unread.add('$name  ${where.single}');
  });
  unread.sort();
  // ignore: avoid_print
  print('UNREAD declared=${found.length} '
      'named-nowhere-else=${unread.length}:\n${unread.join("\n")}');
  // A scanner that reads nothing looks exactly like a clean tree.
  expect(found.length, greaterThan(50), reason: 'the member scan found nothing');
}

final _ref = RegExp(
  r'[A-Za-z0-9_./-]+\.(?:dart|yml|yaml|md|json|ps1)',
);

/// Paths named in comments that resolve to no file, as `path  (source:line)`.
///
/// [files] maps a source path to its text, [exists] answers for a path
/// relative to the repo root, and [names] is every file name in the tree.
List<String> missingRefs(
  Map<String, String> files,
  bool Function(String) exists,
  Iterable<String> names,
) {
  final known = names.toSet();
  final out = <String>[];
  files.forEach((source, text) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final t = line.trimLeft();
      final isComment = t.startsWith('//') ||
          t.startsWith('*') ||
          t.startsWith('#') ||
          t.startsWith('<!--') ||
          source.endsWith('.md');
      if (!isComment) continue;
      // A line may name a file that is gone, as long as it says so: a note
      // about a removed test or a deleted workflow is a record, not a promise.
      final saysGone = RegExp(
        r'\b(gone|removed|deleted|no longer|used to)\b',
        caseSensitive: false,
      ).hasMatch(line);
      // A file the app writes at runtime, named on purpose: allowed, and it
      // has to say so, because the tree cannot hold it.
      final saysRuntime = RegExp(
        r'\bruntime file\b',
        caseSensitive: false,
      ).hasMatch(line);
      for (final m in _ref.allMatches(line)) {
        final raw = m.group(0)!;
        if (saysGone || saysRuntime) continue;
        // A URL is not a path in the tree. The scanner reads
        // https://github.com/.../macos-build.yml as //github.com/.../macos-build.yml
        // because a scheme's colon is not part of a path, and then reports a
        // workflow that is right there in the tree. A README that links to a
        // workflow is not a comment promising a file, which is what this
        // checks.
        final at = m.start;
        final afterScheme = at > 0 && line[at - 1] == ':';
        if (raw.startsWith('//') || afterScheme) continue;
        // A bare file name is not a claim about where a file lives: it is what
        // a queue, a log or a download is called, and the app writes those
        // beside the user's data, not in the tree. Only a path with a
        // directory, or source the tree should hold, is a claim this checks.
        final bare = !raw.contains('/');
        if (bare && !raw.endsWith('.dart') && !raw.endsWith('.md')) continue;
        if (!_resolves(raw, exists, known)) {
          out.add('$raw  ($source:${i + 1})');
        }
      }
    }
  });
  return out;
}

bool _resolves(String raw, bool Function(String) exists, Set<String> names) {
  // A path in prose wears punctuation: a leading backtick or quote, a trailing
  // comma, a closing backtick, a full stop. Strip those, but never a leading
  // dot - `.github/...` is a real path.
  var p = raw.replaceAll(RegExp(r'^[`(\["' "'" r']+'), '');
  p = p.replaceAll(RegExp(r'[`),;:\]"' "'" r']+$'), '');
  while (p.endsWith('.')) {
    p = p.substring(0, p.length - 1);
  }
  if (p.isEmpty) return true;
  if (p.startsWith('./')) p = p.substring(2);
  for (final c in [
    p,
    'lib/$p',
    '.github/$p',
    'test/$p',
    'frames/$p',
    'docs/$p',
    'tool/$p',
  ]) {
    if (exists(c)) return true;
  }
  if (!p.contains('/') && names.contains(p)) return true;
  return false;
}
