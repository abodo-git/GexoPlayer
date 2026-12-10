import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A promise that lives only in a comment has to say so, and say why.
///
/// Not every invariant can be checked mechanically: "the platform session never
/// throws" needs the platform to refuse, which no harness here can make it do.
/// Those stay in the code, marked `observed, not enforced: <why>`, with the why
/// in one clause. Without the clause the marker becomes a filing cabinet - a
/// label that says "we know" without saying whether anything could have checked
/// it, and the next reader cannot tell a still-untestable promise from one that
/// became testable a month ago.
///
/// What it does not check: whether the why is true, or whether the promise
/// should have been tested instead. That needs a reader.
const marker = 'observed, not enforced:';

/// Every marker, with the text that follows it across its own line and the two
/// below, so a why that wraps onto the next line still counts.
List<String> markersWithoutWhy(Map<String, String> files) {
  final out = <String>[];
  files.forEach((path, source) {
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final at = lines[i].indexOf(marker);
      if (at < 0) continue;
      final tail = [
        lines[i].substring(at + marker.length),
        if (i + 1 < lines.length) lines[i + 1],
        if (i + 2 < lines.length) lines[i + 2],
      ].join(' ').replaceAll(RegExp(r'^\s*//+', multiLine: true), ' ');
      final words = tail
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty && w != '//' && w != '///')
          .length;
      if (words < 5) out.add('$path:${i + 1}');
    }
  });
  return out;
}

void main() {
  test('a marker with no reason is reported', () {
    expect(
      markersWithoutWhy({
        'lib/a.dart': '// observed, not enforced:\nvoid f() {}\n',
      }),
      ['lib/a.dart:1'],
    );
  });

  test('a marker with a reason passes, even when it wraps', () {
    expect(
      markersWithoutWhy({
        'lib/a.dart': '// observed, not enforced: the platform session has to\n'
            '// refuse, and no harness here can make it do that.\nvoid f() {}\n',
      }),
      isEmpty,
    );
  });

  test('every marker in lib/ carries why it cannot be checked', () {
    final files = <String, String>{};
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        files[e.path] = e.readAsStringSync();
      }
    }
    final all = files.values.where((s) => s.contains(marker)).length;
    expect(all, greaterThan(0),
        reason: 'the walk found no markers; the path or the wording is wrong');
    expect(markersWithoutWhy(files), isEmpty,
        reason: 'each marker needs one clause saying why nothing can check it');
  });
}
