import 'dart:io';

import 'package:flutter_test/flutter_test.dart';


/// A bare `unawaited(` in lib/ has to say why its failure is not reportable.
///
/// `unawaited(f)` drops a rejection. A survey on 2026-12-10 found 64 sites: 24
/// whose target reports failures itself, 11 that drive a window or tray
/// affordance where nobody could act on a line, and 26 where a person would see
/// the action fail and nothing said so. The 26 went through gxUnawaited.
///
/// The rule here is the one used for the silent catches: the line, or the two
/// lines above it, carries a comment. There is no allowlist of files or
/// functions to keep in step - the next site is fixed by writing down why its
/// failure does not need reporting, which is the thinking the guard exists to
/// force.
///
/// What it does not check: whether the reason is true, or whether the site
/// should have had a notice instead. That needs a reader.
List<String> bareUnawaited(Map<String, String> files) {
  final out = <String>[];
  files.forEach((path, source) {
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('//')) continue;
      if (!line.contains('unawaited(')) continue;
      if (line.contains('gxUnawaited(')) continue;
      final near = [
        if (i > 0) lines[i - 1],
        if (i > 1) lines[i - 2],
      ].any((l) => l.contains('//'));
      if (line.contains('//') || near) continue;
      out.add('$path:${i + 1}');
    }
  });
  return out;
}

void main() {
  group('a bare unawaited', () {
    test('is reported when nothing says why its failure is not reportable', () {
      expect(
        bareUnawaited({
          'lib/a.dart': 'void f() {\n  unawaited(doThing());\n}\n',
        }),
        ['lib/a.dart:2'],
      );
    });

    test('is accepted with a comment on the line', () {
      expect(
        bareUnawaited({
          'lib/a.dart': 'void f() {\n'
              '  unawaited(doThing()); // logs inside\n}\n',
        }),
        isEmpty,
      );
    });

    test('is accepted with a comment just above it', () {
      expect(
        bareUnawaited({
          'lib/a.dart': 'void f() {\n'
              '  // Nothing to report: the tray simply did not pop.\n'
              '  unawaited(popUp());\n}\n',
        }),
        isEmpty,
      );
    });

    test('is not the guarded helper, which is what carries the handler', () {
      expect(
        bareUnawaited({
          'lib/a.dart': 'void f() {\n  gxUnawaited(doThing(), "SITE");\n}\n',
        }),
        isEmpty,
      );
    });
  });

  test('the store and session failures report through the log, not the console',
      () {
    // debugPrint is written to nowhere in a shipped Windows build, and these
    // files' failure lines are the ones a person is asked to send us: the
    // recovery copies, the settings write, the load and restore reasons, the
    // session and the window frame. Each was converted; this keeps the next
    // one from going back to the console, where nobody can read it.
    const reporting = [
      'lib/core/state_store.dart',
      'lib/core/library.dart',
      'lib/core/write_gate.dart',
      'lib/core/audio_service_port.dart',
      'lib/core/window_windows.dart',
    ];
    final offenders = <String>[];
    for (final path in reporting) {
      final source = File(path).readAsStringSync();
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('debugPrint(')) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty,
        reason: 'these lines reach a console a shipped build does not have');
  });

  test('lib/ has no unawaited that drops a rejection without a word', () {
    final files = <String, String>{};
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        files[e.path] = e.readAsStringSync();
      }
    }
    expect(files.length, greaterThan(20), reason: 'the walk found nothing');
    expect(bareUnawaited(files), isEmpty,
        reason: 'each of these needs a comment saying why its failure is not '
            'reportable, or gxUnawaited with a site name');
  });
}
