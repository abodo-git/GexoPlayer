import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/log_cleanup.dart';

/// A path built by gluing a slash onto a string is right on Linux and mixed on
/// Windows, where it is a key that never matches the key the scan stored, or an
/// expectation that disagrees with the path the app reports. Four Windows
/// failures came from this shape, and the sweep that fixed them changed one
/// side of a comparison while leaving the other, which is how vanished_folder
/// broke. Fixing call sites one at a time is how it comes back, so the shape is
/// refused at the tree.
///
/// The rule: a path that meets the filesystem goes through `p.join`, on both
/// sides of every comparison, together. A synthetic key that never meets the
/// filesystem - a library map built by one helper and read by the same helper -
/// stays as it is, because changing one side of those is the bug this guard
/// exists to prevent. Those are named below, one line each, with the reason.
void main() {
  /// Synthetic keys, and only synthetic keys: strings that are dictionary keys
  /// or display labels and never reach a file handle. Each entry says why, and
  /// when it was judged. The count is fixed on purpose - a guard that can grow
  /// quietly is not a guard, so a new entry needs a reason and a date and this
  /// number going up in the same commit.
  const allowed = <({String file, String contains, String why})>[
    (
      file: 'library_genres_folders_fit_test.dart',
      contains: "final path = '/music/album",
      why: 'library map key, built and read by this file only, never opened',
    ),
    (
      file: 'library_recent_playlists_fit_test.dart',
      contains: "final path = '/music/album",
      why: 'library map key, built and read by this file only, never opened',
    ),
    (
      file: 'library_recent_playlists_fit_test.dart',
      contains: "lib.played('/music/album",
      why: 'the same synthetic key handed to played(), no file behind it',
    ),
    (
      file: 'library_store_scale_test.dart',
      contains: "final path = '/music/Artist",
      why: 'synthetic scale-fixture key, 4,000 entries, no files on disk',
    ),
    (
      file: 'playlist_search_scale_test.dart',
      contains: "GxTrack('/music/library/album",
      why: 'synthetic playlist key for the search-scale fixture, never opened',
    ),
  ];

  /// The number of allow-list entries this guard was last reviewed with.
  const allowedCount = 5;

  final shapes = <RegExp>[
    RegExp(r'\$\{[^}]+\}\s*/'), // an interpolation followed by a slash
    RegExp(r'\$\w+\s*/'), // the same, short form
    RegExp(r"\+\s*'/'"), // a slash concatenated onto a string
    RegExp(r'\+\s*"/"'),
  ];

  List<({String file, int line, String text})> sites(List<File> files) {
    final found = <({String file, int line, String text})>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (shapes.any((shape) => shape.hasMatch(line))) {
          found.add((file: p.basename(f.path), line: i + 1, text: line.trim()));
        }
      }
    }
    return found;
  }

  bool isAllowed(({String file, int line, String text}) s) => allowed.any(
      (a) => s.file == a.file && s.text.contains(a.contains));

  test('every test path that meets the filesystem goes through p.join', () {
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('_test.dart'))
        .where((f) => !f.path.endsWith('path_shape_guard_test.dart'))
        .toList();
    // The scan has to be looking at the whole test tree, not at nothing.
    expect(files.length, greaterThan(150),
        reason: 'scanned ${files.length} test files');
    expect(
      files.any((f) => f.readAsStringSync().contains('p.join(')),
      isTrue,
      reason: 'the tree does build paths the right way, so the scan is reading '
          'real code',
    );

    final found = sites(files);
    expect(found, isNotEmpty,
        reason: 'the synthetic keys below are still there, so a scan that '
            'finds nothing is not reading the tree');

    final unexplained = found.where((s) => !isAllowed(s)).toList();
    expect(unexplained, isEmpty,
        reason: 'build these with p.join, both sides of any comparison:\n'
            '${unexplained.take(40).map((s) => '${s.file}:${s.line}: ${s.text}').join('\n')}'
            '${unexplained.length > 40 ? '\n...and ${unexplained.length - 40} more' : ''}');

    // An allow-list that no longer matches anything is a reason that has gone
    // stale: the code moved and nobody looked again.
    final stale = allowed
        .where((a) => !found.any(
            (s) => s.file == a.file && s.text.contains(a.contains)))
        .map((a) => '${a.file}: ${a.contains}')
        .toList();
    expect(stale, isEmpty, reason: 'stale allow-list entries: $stale');
  });

  /// Strings in lib/ with the same shape that are not paths, each with the
  /// reason and the date it was judged.
  const libAllowed = <({String file, String contains, String why})>[
    (
      file: 'player_page.dart',
      contains: "\${hits.length}/\${p.length}",
      why: 'a count drawn as "3/12", not a path',
    ),
    (
      file: 'playlist_picker.dart',
      contains: "\${shown.length}/\${all.length}",
      why: 'a count drawn as "3/12", not a path',
    ),
    (
      file: 'player_page.dart',
      contains: "'\$found / \$n'",
      why: 'a count drawn as "3 / 12" in the search line, not a path',
    ),
    (
      file: 'audio_engine.dart',
      contains: 'af-metadata/\$label/\$levelPropertyKey',
      why: 'an mpv property name the filter answers on, not a path',
    ),
  ];
  const libAllowedCount = 4;

  test('no lib code builds a path with a glued separator', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThan(30),
        reason: 'scanned ${files.length} lib files');
    final found = sites(files);
    expect(found, isNotEmpty,
        reason: 'the allowed strings are still there, so a scan that finds '
            'nothing is not reading the tree');
    final unexplained = found
        .where((s) => !libAllowed.any((a) => s.file == a.file && s.text.contains(a.contains)))
        .toList();
    expect(unexplained, isEmpty,
        reason: 'a path in the app goes through p.join, both sides of any '
            'comparison:\n'
            '${unexplained.map((s) => '${s.file}:${s.line}: ${s.text}').join('\n')}');
    final stale = libAllowed
        .where((a) => !found.any((s) => s.file == a.file && s.text.contains(a.contains)))
        .map((a) => '${a.file}: ${a.contains}')
        .toList();
    expect(stale, isEmpty, reason: 'stale allow-list entries: $stale');
    expect(libAllowed, hasLength(libAllowedCount),
        reason: 'a new entry needs a reason, a date and this count going up in '
            'the same commit');
  });

  test('the allow-list cannot grow without being noticed', () {
    expect(allowed, hasLength(allowedCount),
        reason: 'a new synthetic key needs a reason, a date and this count '
            'going up in the same commit');
    for (final a in allowed) {
      expect(a.why.trim(), isNotEmpty, reason: '${a.file} has no reason');
    }
  });

  test('the scan catches the shape it exists for', () {
    final dir = Directory.systemTemp.createTempSync('gexo_path_shape_');
    addTearDown(() => deleteTestDir(dir));
    final planted = File(p.join(dir.path, 'planted_test.dart'))
      ..writeAsStringSync(
        'final f = File(\'\${dir.path}/a.mp3\');\n'
        'final g = dir.path + \'/\' + name;\n',
      );
    final caught = sites([planted]);
    expect(caught, hasLength(2), reason: 'both shapes, one line each: $caught');
    // And the allow-list must not swallow a planted case: no entry names this
    // file, so it stays unexplained.
    expect(caught.where(isAllowed), isEmpty);
  });
}
