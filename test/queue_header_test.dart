// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

/// The queue header prints a count and a length, and the length is a sum of
/// what the tracks actually carry. It is asserted as rendered text, because
/// what breaks in a header is the layout and the assembled string, not the
/// arithmetic on its own.
void main() {
  group('the queue header', () {
    test('counts what is known instead of summing nulls', () {
      final pl = GxPlaylist()
        ..add([
          GxTrack('/m/a.mp3', 'A'),
          GxTrack('/m/b.mp3', 'B'),
        ]);
      expect(pl.knownDurations, 0);
      expect(pl.totalDuration, Duration.zero);
      pl.tracks[0].duration = const Duration(minutes: 3);
      expect(pl.knownDurations, 1);
      expect(pl.totalDuration, const Duration(minutes: 3));
      pl.tracks[1].duration = const Duration(minutes: 4);
      expect(pl.knownDurations, 2);
      expect(pl.totalDuration, const Duration(minutes: 7));
    });

    testWidgets('renders the count and the summed length', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: [
              GxTrack('/m/a.mp3', 'A')..duration = const Duration(minutes: 3),
              GxTrack('/m/b.mp3', 'B')..duration = const Duration(minutes: 4),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header =
          tester.widget<Text>(find.byKey(const ValueKey('queue-total')));
      expect(header.data, '${trTracks(2)}  \u00b7  7:00');
    });
  });
}
