import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/lyrics.dart';

/// Lines that share a stamp must stay in the order the file wrote them.
///
/// Two lines on one stamp is not a malformed file: it is how simultaneous
/// vocals are written, and it is what an [offset:] produces when it pulls
/// several lines onto 0:00. The sort that orders the parsed lines by time was
/// unstable, so a shared stamp could come back swapped - the listener reads the
/// song's lines in the wrong order and nothing in the result says so.
void main() {
  String twoPerStamp(int n) => [
        for (var i = 0; i < n; i++)
          ...['[00:${(i * 3).toString().padLeft(2, '0')}.00]a$i',
              '[00:${(i * 3).toString().padLeft(2, '0')}.00]b$i'],
      ].join('\n');

  test('a shared stamp keeps the file order', () {
    // Forty lines, twenty stamps: enough lines for the unstable path to run.
    final l = GxLyrics.parse(twoPerStamp(20));
    final want = [for (var i = 0; i < 20; i++) ...['a$i', 'b$i']];
    expect(l.lines.map((e) => e.text).toList(), want,
        reason: 'the file wrote a then b on each stamp; a swapped pair means '
            'the sort decided the order, not the file');
  });

  test('an offset that collapses lines onto zero keeps their order', () {
    final l = GxLyrics.parse('[offset:5000]\n[00:00.00]first\n'
        '[00:02.00]second\n[00:04.00]third\n[00:06.00]fourth\n');
    expect(l.lines.map((e) => e.text).toList(),
        ['first', 'second', 'third', 'fourth']);
    expect(l.lines.map((e) => e.time.inMilliseconds).toList(),
        [0, 0, 0, 1000],
        reason: 'a line cannot start before the track does, so the offset '
            'lands three of them on 0:00 - the count is the file\'s own '
            'contradiction, and it is recorded rather than hidden');
    expect(l.indexAt(Duration.zero), 2,
        reason: 'at 0:00 the band can show one line, and the last of the '
            'collapsed group is the one whose moment has come');
  });
}
