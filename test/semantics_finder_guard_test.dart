import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `tester.getSemantics(finder)` returns the nearest ancestor node, and for
/// several controls that ancestor is empty: no label, no value, no actions.
/// It reads exactly like a control with no accessibility at all, which is how
/// two probes this afternoon reported the opposite of the truth.
///
/// Two ways to ask are allowed, and both are checked here:
///   - `semanticsSaying(...)` in test/support.dart walks the tree to the node
///     that says what the test expects. That is the way to ask what a control
///     announces.
///   - a raw `tester.getSemantics(` is allowed only on a line carrying
///     `// semantics: subtree root`, which says the test wants the subtree
///     under the finder rather than the control's own node.
///
/// The guard is mechanical because a comment alone was the thing that failed.
void main() {
  test('every raw getSemantics says why it is not using the helper', () {
    const allowMarker = 'semantics: subtree root';
    final offenders = <String>[];
    for (final dir in ['test', 'frames']) {
      for (final f in Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (f.path.endsWith('support.dart')) continue; // the helper itself
        if (f.path.endsWith('semantics_finder_guard_test.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!lines[i].contains('getSemantics(')) continue;
          if (lines[i].contains('///') || lines[i].contains('// ')) {
            // a doc comment line describing the problem is not a call
            if (!lines[i].contains('tester.getSemantics(')) continue;
          }
          // The marker may sit up to three lines above the call, because the
          // reason is worth a sentence and a one-line comment forced people to
          // truncate it.
          final near = [
            for (var k = i - 3; k <= i + 1; k++)
              if (k >= 0 && k < lines.length) lines[k],
          ].join('\n');
          if (!near.contains(allowMarker)) {
            offenders.add('${f.path}:${i + 1}  ${lines[i].trim()}');
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'a raw getSemantics can return an empty ancestor node and read as '
          'no accessibility at all. Use semanticsSaying from test/support.dart, '
          'or mark the line "$allowMarker" and say what the subtree is for:\n'
          '${offenders.join('\n')}',
    );
  });
}
