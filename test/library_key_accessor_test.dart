import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';

/// The library stores the key it is handed. A scan stores the machine's own
/// form; a playlist written elsewhere, a drop from Explorer, or an argument on
/// the command line can hand the same file with the other separator. Before
/// this, the row was there and the lookup said it was not, so the file showed
/// as absent while it sat on screen.
void main() {
  test('a forward-slash key finds the row stored with backslashes', () {
    final lib = GxLibrary();
    lib.entries[r'C:\music\a.mp3'] = GxEntry(r'C:\music\a.mp3', 'a');
    expect(lib.entries['C:/music/a.mp3'], isNotNull,
        reason: 'the same file written the other way round');
  });

  test('a backslash key finds the row stored with forward slashes', () {
    final lib = GxLibrary();
    lib.entries['C:/music/b.mp3'] = GxEntry('C:/music/b.mp3', 'b');
    expect(lib.entries[r'C:\music\b.mp3'], isNotNull);
  });

  test('a UNC path answers either way', () {
    final lib = GxLibrary();
    lib.entries[r'\\host\share\c.mp3'] = GxEntry(r'\\host\share\c.mp3', 'c');
    expect(lib.entries['//host/share/c.mp3'], isNotNull);
  });

  test('the lookups the app uses go through the same door', () {
    final lib = GxLibrary();
    lib.entries[r'C:\music\d.mp3'] = GxEntry(r'C:\music\d.mp3', 'd');
    expect(lib.isPresent('C:/music/d.mp3'), isTrue,
        reason: 'a row that cannot play is not what this is about');
    expect(lib.toggleFavorite('C:/music/d.mp3'), isTrue,
        reason: 'a favourite toggled through the other separator lands');
    expect(lib.noteDuration('C:/music/d.mp3', 1234), isTrue);
    expect(lib.favorites, contains(r'C:\music\d.mp3'),
        reason: 'the favourite is recorded against the stored key, not the '
            'spelling the caller used');
    expect(lib.entries[r'C:\music\d.mp3']!.durationMs, 1234);
  });

  test('a different file still misses', () {
    final lib = GxLibrary();
    lib.entries[r'C:\music\e.mp3'] = GxEntry(r'C:\music\e.mp3', 'e');
    expect(lib.entries['C:/music/f.mp3'], isNull);
  });

  test('a POSIX path that really contains a backslash is left alone', () {
    // A backslash is an ordinary character in a POSIX file name. Folding it
    // into a separator would turn two different files into one row.
    final lib = GxLibrary();
    lib.entries['/music/odd\\name.mp3'] = GxEntry('/music/odd\\name.mp3', 'odd');
    expect(lib.entries['/music/odd/name.mp3'], isNull,
        reason: 'not the same file, whatever the separators look like');
    expect(lib.entries['/music/odd\\name.mp3'], isNotNull);
  });
}
