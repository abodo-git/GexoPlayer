// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

// The player header sums the lengths on the live tracks. The playlist editor
// sums the index. They are different objects, and when the index has not been
// told a file's length the editor says 0:00 about a list the player is playing
// and can measure - his frame showed "569 مقطعة · 0:00" beside a header that
// read 56:46:16.
//
// So the editor counts a length it can see on the queue as well, and the index
// learns lengths as they are read rather than only from a scan.

const a = '/m/a.mp3';
const b = '/m/b.mp3';

Future<void> openEditor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('playlist-chip')));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(tr('Playlist actions')).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Edit tracks'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the editor counts a length the queue knows but the index does not',
      (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final lib = GxLibrary();
    // Only one of the two files has ever been scanned.
    lib.entries[a] = GxEntry(a, 'A', durationMs: 180000);
    lib.createPlaylist('Morning', paths: [a, b], id: 'pl-a');

    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialLibrary: lib,
        initialTracks: [
          GxTrack(a, 'A')..duration = const Duration(minutes: 3),
          GxTrack(b, 'B')..duration = const Duration(minutes: 4),
        ],
      ),
    ));
    await tester.pump();
    await openEditor(tester);

    expect(find.text('${trTracks(2)} · 7:00'), findsOneWidget,
        reason: '3:00 from the index and 4:00 from the queue behind it');
  });

  test('a length read from a file goes into the index', () {
    final lib = GxLibrary()..entries[a] = GxEntry(a, 'A');
    expect(lib.entries[a]!.durationMs, isNull);
    expect(lib.noteDuration(a, 180000), isTrue);
    expect(lib.entries[a]!.durationMs, 180000);
    // The same length again changes nothing, so a caller does not save twice.
    expect(lib.noteDuration(a, 180000), isFalse);
    // A file the index has never seen is not invented into it.
    expect(lib.noteDuration(b, 240000), isFalse);
    expect(lib.entries.containsKey(b), isFalse);
    // Junk is ignored rather than stored.
    expect(lib.noteDuration(a, null), isFalse);
    expect(lib.noteDuration(a, 0), isFalse);
  });
}
