// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

/// The queue header's second half is a length, and a length it does not know
/// must not be printed as 0:00.
///
/// He read "569 مقطعة · 0:00" as a defect, which it was: the sum of durations
/// that have not been read yet is zero, and zero printed next to a track count
/// looks like a claim about the playlist rather than an absence of data.
void main() {
  group('the total', () {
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

    test('reads as count alone, then count plus a marked total', () {
      final n = 569;
      // Nothing read yet: no length at all, not 0:00.
      expect(queueTotalLabel(n, 0, Duration.zero), trTracks(n));
      // Part read: the sum is shown, marked as not the whole list.
      expect(queueTotalLabel(n, 12, const Duration(hours: 1)),
          '${trTracks(n)}  \u00b7  1:00:00+');
      // Every track read: the sum stands on its own.
      expect(queueTotalLabel(n, n, const Duration(hours: 30)),
          '${trTracks(n)}  \u00b7  30:00:00');
      // A search still shows the match count, unchanged.
      expect(queueTotalLabel(n, n, const Duration(hours: 30), found: 4),
          '4 / $n');
    });

    testWidgets('is left off the header until it is known, then marked partial',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: [
              GxTrack('/m/a.mp3', 'A'),
              GxTrack('/m/b.mp3', 'B'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The seek bar's own time labels read 0:00 too, and they are correct -
      // nothing is playing. The header carries its own key, so the check lands
      // on the header and not on those labels.
      final header = tester.widget<Text>(find.byKey(const ValueKey('queue-total')));
      expect(header.data, trTracks(2),
          reason: 'an unknown length must not be printed as zero');
      expect(header.data, isNot(contains('0:00')));
    });
  });
}
