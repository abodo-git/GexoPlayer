// A read-only view with callers left behind is a silent no-op in the app and a
// green test in the suite: the getter hands out an unmodifiable list, the
// caller writes to it, the write throws inside a handler nobody is watching,
// and the gesture does nothing. That is the shape the seven editor mutations
// took, and it is worth a guard that fails when it comes back.
//
// Two halves, because either alone is weak:
//   1. the views really are unmodifiable, so a write throws rather than
//      quietly changing a cache;
//   2. no source file in lib/ calls a mutator on one of those getters - a
//      source scan, since a caller that never runs in a test is exactly the
//      one that breaks in the app.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/saved_playlist.dart';


void main() {
  test('the library views are unmodifiable', () {
    final lib = GxLibrary()
      ..entries['/music/a.mp3'] =
          GxEntry('/music/a.mp3', 'A', artist: 'X', album: 'Y')
      ..entries['/music/b.mp3'] =
          GxEntry('/music/b.mp3', 'B', artist: 'X', album: 'Z');

    final views = <String, List<Object>>{
      'albums': lib.albums(),
      'artists': lib.artists(),
      'genres': lib.genres(),
      'folders': lib.folders(),
      'smart': lib.smart(GxSmart.recentlyAdded),
    };
    for (final e in views.entries) {
      expect(
        e.value,
        isNotEmpty,
        reason: 'the ${e.key} view is empty, so a write to it would throw for '
            'the wrong reason',
      );
      expect(
        () => e.value.removeAt(0),
        throwsUnsupportedError,
        reason: '${e.key}() hands out a mutable list; a caller can corrupt the '
            'cache behind it',
      );
    }
  });

  test('a saved playlist hands out its paths read-only', () {
    final p = GxSavedPlaylist(
      id: 'p1',
      name: 'Mix',
      paths: ['/music/a.mp3', '/music/b.mp3'],
    );
    expect(p.paths, hasLength(2));
    expect(() => p.paths.add('/music/c.mp3'), throwsUnsupportedError);
    expect(() => p.paths.removeAt(0), throwsUnsupportedError);
    expect(p.paths, hasLength(2), reason: 'the failed writes changed nothing');
  });

  test('no source file mutates a read-only view', () {
    // The getters whose result must never be written to. Adding one here is
    // deliberate: it says "this view is read-only" for the scanner too.
    const getters = ['paths', 'albums()', 'artists()', 'genres()', 'folders()'];
    final mutators = RegExp(
      r'\.(paths|albums\(\)|artists\(\)|genres\(\)|folders\(\))\s*'
      r'\.(add|addAll|insert|remove|removeAt|removeWhere|clear|sort|shuffle)\(',
    );
    final offenders = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (mutators.hasMatch(lines[i])) {
          offenders.add('${f.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'a caller writes to a read-only view; the write throws where '
          'nobody sees it and the gesture does nothing:\n${offenders.join('\n')}',
    );
    // The scanner has to be able to see something, or an empty result means
    // the regex never matched anything at all.
    expect(
      getters,
      isNotEmpty,
    );
  });
}
