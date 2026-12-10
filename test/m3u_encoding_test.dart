import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/m3u.dart';

/// A .m3u with no declared encoding, read without throwing.
///
/// The defect this covers: a playlist written by a Windows-era player in the
/// system code page is not valid UTF-8, `readAsString` threw on it, and the
/// person was told "could not read that playlist file" about a file that was
/// fine. Reading it as latin-1 keeps every ASCII path exact, so the import
/// works and only the non-ASCII names are wrong - and the caller is told, so
/// that wrongness has somewhere to be said.
void main() {
  test('UTF-8 bytes are read as UTF-8 and say so', () {
    final bytes = utf8.encode('#EXTM3U\nC:\\Music\\أغنية.mp3\n');
    final read = GxM3u.decodeBytes(bytes);
    expect(read.utf8, isTrue);
    expect(read.text, contains('أغنية'));
  });

  test('bytes that are not UTF-8 are read as latin-1, not thrown away', () {
    // 0xE9 is 'é' in latin-1 and an invalid UTF-8 continuation on its own.
    final bytes = <int>[
      ...ascii.encode('#EXTM3U\nC:\\Music\\Caf'),
      0xE9,
      ...ascii.encode('.mp3\n'),
    ];
    final read = GxM3u.decodeBytes(bytes);
    expect(read.utf8, isFalse);
    expect(read.text, contains('Café'));
    final paths = GxM3u.decode(read.text);
    expect(paths, ['C:\\Music\\Café.mp3'],
        reason: 'the ASCII part of the path is exact, which is what makes the '
            'import work at all');
  });

  test('a byte order mark is still stripped by the parser', () {
    final bytes = <int>[0xEF, 0xBB, 0xBF, ...utf8.encode('a.mp3\n')];
    final read = GxM3u.decodeBytes(bytes);
    expect(read.utf8, isTrue);
    expect(GxM3u.decode(read.text), ['a.mp3']);
  });

  test('an empty file reads as empty text and no paths', () {
    final read = GxM3u.decodeBytes(const <int>[]);
    expect(read.utf8, isTrue);
    expect(GxM3u.decode(read.text), isEmpty);
  });
}
