import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';

/// What the "cannot play" number costs on a library that is actually big.
///
/// The library page asks for it once per playlist row on every build, so the
/// question is not whether one call is fast but whether a render can afford it.
/// The clock is printed, never asserted - a wall-clock assertion in CI fails on
/// a busy runner and passes on a fast one. What is asserted is the answer.
void main() {
  const rows = 40000;
  const flagged = 1000;

  test('a forty-thousand row playlist counts its missing rows', () {
    final lib = GxLibrary();
    final paths = <String>[];
    for (var i = 0; i < rows; i++) {
      final path = '/lib/track_$i.mp3';
      paths.add(path);
      lib.entries[path] = GxEntry(path, 'Track $i');
    }
    for (var i = 0; i < flagged; i++) {
      lib.entries[paths[i]]!.missing = true;
    }
    final p = lib.createPlaylist('Everything', paths: paths)!;

    // Warm up, then measure. One run of either would measure the JIT.
    for (var i = 0; i < 5; i++) {
      lib.missingCountIn(p);
      lib.missingIn(p);
    }
    const runs = 50;
    final last = paths.last;

    // Cold: the count after the flags changed, which is the call that has to
    // walk the playlist. The toggle is what a skip or a scan does.
    final swCold = Stopwatch()..start();
    var cold = 0;
    for (var i = 0; i < 20; i++) {
      lib.noteMissing(last, missing: i.isEven);
      cold = lib.missingCountIn(p);
    }
    swCold.stop();
    final coldUs = swCold.elapsedMicroseconds / 20;
    lib.noteMissing(last, missing: false);

    // Warm: what a build asks for when nothing changed, which is every frame
    // that is not a skip or a scan.
    final swCached = Stopwatch()..start();
    var cached = 0;
    for (var i = 0; i < runs; i++) {
      cached = lib.missingCountIn(p);
    }
    swCached.stop();
    final cachedUs = swCached.elapsedMicroseconds / runs;

    final swList = Stopwatch()..start();
    var list = <String>[];
    for (var i = 0; i < runs; i++) {
      list = lib.missingIn(p);
    }
    swList.stop();
    final listUs = swList.elapsedMicroseconds / runs;

    debugPrint(
      'SCALE rows=$rows flagged=$flagged '
      'cold=${coldUs.toStringAsFixed(1)}us '
      'cached=${cachedUs.toStringAsFixed(2)}us '
      'list=${listUs.toStringAsFixed(1)}us '
      'perFrame64rows_cached=${(cachedUs * 64 / 1000).toStringAsFixed(3)}ms '
      'perFrame64rows_cold=${(coldUs * 64 / 1000).toStringAsFixed(2)}ms',
    );

    expect(cached, flagged);
    expect(cold, isNotNull);
    expect(list.length, flagged);
    expect(list.first, paths.first);
  });
}
