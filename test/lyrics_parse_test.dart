import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/lyrics.dart';

/// An enhanced .lrc carries a time for every word inside the line:
/// `[00:12.34]<00:12.34>Hel<00:12.60>lo`. This player shows a line at once and
/// has no use for word times, and the tags used to reach the screen: the band
/// read `"<00:12.34>Hel<00:12.60>lo <00:13.00>world"`. Measured on the parser
/// before the fix, not assumed - the probe printed exactly that.
void main() {
  test('word timings inside a line are removed from the text', () {
    final l = GxLyrics.parse(
        '[00:12.34]<00:12.34>Hel<00:12.60>lo <00:13.00>world\n'
        '[00:15.00]<00:15.00>second line\n');
    expect(l.lines.length, 2);
    expect(l.lines.first.text, 'Hello world');
    expect(l.lines.first.time, const Duration(seconds: 12, milliseconds: 340));
    expect(l.lines.last.text, 'second line');
    expect(l.synced, isTrue, reason: 'the line still has its own timestamp');
  });

  test('a line that only has word timings keeps its place as an empty line', () {
    final l = GxLyrics.parse('[00:01.00]<00:01.00>\n[00:03.00]text\n');
    expect(l.lines.length, 2);
    expect(l.lines.first.text, '');
    expect(l.lines.first.time, const Duration(seconds: 1));
  });

  test('an ordinary less-than in a lyric is not a tag', () {
    final l = GxLyrics.parse('[00:01.00]one < two <00:02.00> and three\n');
    expect(l.lines.single.text, 'one < two  and three');
  });

  test('two timestamps on one line give both the same text', () {
    final l = GxLyrics.parse('[00:01.00][00:05.00]<00:05.00>chorus\n');
    expect(l.lines.map((x) => x.text).toList(), ['chorus', 'chorus']);
    expect(l.lines.map((x) => x.time.inSeconds).toList(), [1, 5]);
  });
}
