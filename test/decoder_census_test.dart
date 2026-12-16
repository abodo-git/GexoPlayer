// gate: guard
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/decoder_census.dart';

/// The decoder census: every call that reaches a decoder is either on a named
/// side or on the audible side with a reason why the other side is not
/// involved.
///
/// The red direction that matters is removing a reason, not removing a call: a
/// guard that only fired on a missing call would pass the case that actually
/// recurs - a call that reaches one decoder because nobody thought about the
/// second one.
///
/// Held here:
///   - the counts are in the line, so the number is visible every cycle;
///   - an audible-side call with no reason fails and names its line;
///   - the same call with a reason above it passes;
///   - a call on a named side needs no reason, because it says which side it
///     means;
///   - a comment line is not a call site, or the census would count its own
///     documentation;
///   - an empty census is not a pass;
///   - and the engine as it stands has no unreasoned audible-side call, which
///     is the case that matters for tonight's work.
void main() {
  test('an audible-side call with no reason is named', () {
    final result = decoderCensus('void f() {\n  await audible.stop();\n}\n');
    expect(result.ok, isFalse);
    expect(result.missing, [2]);
    expect(result.line, contains('1 without'));
    expect(result.line, contains('FAIL'));
  });

  test('a reason on the line, or the two above it, is enough', () {
    final onLine = decoderCensus(
        'void f() {\n  await audible.stop(); // one side: the room is empty\n}\n');
    expect(onLine.ok, isTrue, reason: onLine.line);
    final above = decoderCensus('void f() {\n'
        '  // one side: nothing is playing, so there is no second side\n'
        '  await audible.stop();\n}\n');
    expect(above.ok, isTrue, reason: above.line);
  });

  test('a call on a named side needs no reason', () {
    final result = decoderCensus(
        'void f() {\n  await into.setSpeed(1.5);\n  await spare.stop();\n}\n');
    expect(result.ok, isTrue, reason: result.line);
    expect(result.line, contains('2 on a named side'));
    expect(result.line, contains('0 on the audible side'));
  });

  test('the counts are in the line', () {
    final result = decoderCensus('void f() {\n'
        '  await audible.seek(at);\n'
        '  await into.stop();\n'
        '  await audible.stop(); // one side: nothing else is open\n'
        '}\n');
    expect(result.line, contains('3 sites'));
    expect(result.line, contains('1 on a named side'));
    expect(result.line, contains('2 on the audible side'));
    expect(result.line, contains('1 with a reason'));
    expect(result.line, contains('1 without'));
  });

  test('a comment that names a call is not a call site', () {
    final result = decoderCensus('// audible.stop() is described here\n'
        'void f() {\n'
        '  await into.stop();\n'
        '}\n');
    expect(result.line, contains('1 sites'), reason: result.line);
  });

  test('a census of nothing is not a pass', () {
    final result = decoderCensus('void f() {}\n');
    expect(result.ok, isFalse);
    expect(result.line, contains('not a pass'));
  });

  test('the engine has no unreasoned audible-side call', () {
    final source = File('lib/core/audio_engine.dart').readAsStringSync();
    final result = decoderCensus(source);
    expect(result.missing, isEmpty,
        reason: 'these lines reach the audible side and do not say why the other '
            'side is not involved: ${result.missing.join(", ")}');
    expect(result.ok, isTrue);
    // ignore: avoid_print
    print(result.line);
  });
}
