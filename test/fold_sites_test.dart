import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter_test/flutter_test.dart';

/// Folding text that is searched *in* at the call site is a fold-per-entry
/// loop: the library search did it, then the playlist search did it again, and
/// the playlist picker did it three times per row per keystroke. Fixing each
/// call site in turn is how it came back. So the raw fold is kept out of the
/// places that can write such a loop, and this fails when one appears.
void main() {
  /// Files allowed to fold raw text, because they are the things that own it.
  const allowed = {
    'lib/core/text_fold.dart', // the implementation itself
    'lib/core/library.dart', // GxEntry.folded
    'lib/core/playlist.dart', // GxPlaylist, via the track's folded text
    'lib/core/track.dart', // GxTrack.folded
  };

  /// A path as the repository writes it, whichever separator this machine
  /// hands back: a Windows checkout reports lib\core\library.dart, and the
  /// allowlist above is written the way the repository is.
  String repoPath(String path) => path.replaceAll(r'\', '/');

  List<String> offenders(List<File> files, String needle) => [
    for (final f in files)
      for (final line in f.readAsLinesSync())
        if (line.contains(needle) && !line.trimLeft().startsWith('//'))
          '${f.path}: ${line.trim()}',
  ];

  test('lib/ui never folds raw text', () {
    final files = Directory('lib/ui')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    // The scan has to be looking at real code: these files do fold queries.
    expect(
      files.any((f) => f.readAsStringSync().contains('foldQuery(')),
      isTrue,
      reason: 'the scan found no foldQuery call, so it is not reading lib/ui',
    );
    final bad = offenders(files, 'foldForSearch(');
    expect(
      bad,
      isEmpty,
      reason: 'raw folding in the UI is a fold-per-entry loop:\n${bad.join('\n')}',
    );
  });

  test('outside the files that own folded text, nothing folds', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !allowed.contains(repoPath(f.path)))
        .toList();
    expect(files.length, greaterThan(20), reason: 'the scan is not walking lib');
    final bad = offenders(files, 'foldForSearch(');
    expect(
      bad,
      isEmpty,
      reason: 'a new fold-per-entry loop:\n${bad.join('\n')}',
    );
  });

  test('the scan fails on a planted call', () {
    // The control: the same check, on a file that has the call it forbids.
    final dir = Directory.systemTemp.createTempSync('gxfold');
    final f = File(p.join(dir.path, 'planted.dart'))
      ..writeAsStringSync('final x = foldForSearch(row.title);');
    final bad = offenders([f], 'foldForSearch(');
    expect(bad, hasLength(1), reason: 'the scan cannot see a raw fold');
    dir.deleteSync(recursive: true);
  });
}
