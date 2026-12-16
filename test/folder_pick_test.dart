import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/folder_pick.dart';

/// pickDirectory hands back a Uri, and only some of those describe a folder on
/// this machine. The scan that follows takes a path, so the decision about
/// which URIs convert has to be made once, here, and it has to say no out loud
/// instead of throwing from inside toFilePath.
void main() {
  test('a cancelled pick has no path', () {
    expect(folderPathOf(null), isNull);
  });

  test('a file uri becomes a path', () {
    // A Windows checkout answers with backslashes, which is the right answer
    // for a Windows path; the assertion is about the conversion, not the
    // separator this machine happens to use.
    expect(
      folderPathOf(Uri.parse('file:///home/me/Music'))!.replaceAll(r'\', '/'),
      '/home/me/Music',
    );
  });

  test('a windows file uri becomes a path', () {
    final path = folderPathOf(Uri.parse('file:///C:/Users/me/Music'));
    expect(path, isNotNull);
    expect(path!.replaceAll(r'\', '/'), endsWith('C:/Users/me/Music'));
  });

  test('a content uri is refused rather than converted', () {
    final content = Uri.parse(
      'content://com.android.externalstorage.documents/tree/primary%3AMusic',
    );
    expect(folderPathOf(content), isNull);
  });

  test('a remote uri is not a folder on this machine', () {
    expect(folderPathOf(Uri.parse('https://example.com/music')), isNull);
  });
}
