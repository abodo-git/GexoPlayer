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
/// The queue's floor, at 360x480 at 2x in both languages.
///
/// At the floor with 2x text the page header and the now-playing strip took all
/// but 12 pixels of the body: the queue panel fell below its own 46-pixel header
/// and its list viewport came out 0 tall, so a lazy list built nothing and the
/// queue drew no row at all. No overflow was reported anywhere. With no row there
/// is no track to tap and no track actions button, so every row action - Edit
/// tags among them - was unreachable at the floor at 2x.
///
/// Fixed in the page, not in the test: the queue keeps a hard floor of its header
/// plus one row at the scale in force, and the now-playing strip is the block that
/// gives way, to zero if it has to. Measured after the fix: 1x body 203..255 with
/// the strip drawn and one row, 2x body 107..181 in English and 107..231 in Arabic
/// with the strip given up and two rows.
///
/// Plant: the strip allowed to stay regardless of the room. Both 2x cases fail with
/// "the strip is still on the page while the queue is at its floor", and the queue
/// goes back to 203..231 - so the case measures the giving-way and not just the row.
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

  // The header row itself at a large text setting: a chip that gives, a count
  // that is one line, and a 44 square button. At 360 wide in Arabic at 2x those
  // three share about 330 pixels, so the row is where the chip runs out of room
  // first - and a chip that runs out silently is a queue name nobody can read.
  //
  // Thresholds, named first, in every case: the header row is inside the window,
  // the chip, the count and the select button are each inside the row, the count
  // is one line that needs no more height than its box, the select button is at
  // least 44 square, and nothing overflows.
  //
  // This found a real overflow. At 360x480 with 2x text in English the page
  // handed the queue panel 24 pixels - the now-playing block above it takes
  // everything else - and the panel's column, which needs 46 for its header
  // alone, overflowed by 22. Arabic at the same size did not: the now-playing
  // block comes out a little shorter there, which is why one case was not enough.
  //
  // The panel now holds whatever height it is handed: when the room left is
  // shorter than the header it shows the header, scrolling, instead of a body
  // with no room and a header cut by the edge. The plant is the pre-fix state -
  // remove the LayoutBuilder - and the English 360x480 case fails with "A
  // RenderFlex overflowed by 22 pixels on the bottom" while the two Arabic cases
  // still pass, so the case that found it is the one that proves it.
  //
  // Measured after the fix: chip 163 wide at 360 and 378 at 900, the count on one
  // line needing 31 and having 31, the select button 44x44, no overflow.
  for (final c in <(Size, double, GxLang)>[
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the queue header holds its three parts at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
        '${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            GxTrack('/m/a.mp3', 'A')..duration = const Duration(minutes: 3),
            GxTrack('/m/b.mp3', 'B')..duration = const Duration(minutes: 4),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      final window = Offset.zero & c.$1;
      final chip = tester.getRect(find.byKey(const ValueKey('playlist-chip')));
      final count = tester.getRect(find.byKey(const ValueKey('queue-total')));
      final select = tester.getRect(find.byKey(const ValueKey('queue-select')));
      final countBox =
          tester.renderObject<RenderBox>(find.byKey(const ValueKey('queue-total')));
      final need = countBox.getMaxIntrinsicHeight(countBox.size.width);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('queue header ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: chip ${chip.width.toStringAsFixed(0)} wide, '
          'count ${count.width.toStringAsFixed(0)}x'
          '${count.height.toStringAsFixed(1)} needs '
          '${need.toStringAsFixed(1)}, select '
          '${select.width.toStringAsFixed(0)}x'
          '${select.height.toStringAsFixed(0)}, '
          'overflow ${overflow ?? "none"}');

      for (final part in [chip, count, select]) {
        expect(part.left, greaterThanOrEqualTo(window.left - 0.5),
            reason: 'a part of the header starts off the window: $part');
        expect(part.right, lessThanOrEqualTo(window.right + 0.5),
            reason: 'a part of the header runs '
                '${part.right - window.right} px off the window');
      }
      expect(need, lessThanOrEqualTo(count.height + 0.5),
          reason: 'the count needs ${need.toStringAsFixed(1)} in a box of '
              '${count.height.toStringAsFixed(1)}: it is cut');
      expect(select.width, greaterThanOrEqualTo(43.5));
      expect(select.height, greaterThanOrEqualTo(43.5),
          reason: 'the select button is '
              '${select.width.toStringAsFixed(0)}x'
              '${select.height.toStringAsFixed(0)}, under 44');
      expect(overflow, isNull,
          reason: 'the queue header overflowed at ${c.$2}x');
    });
  }

  // An empty queue: the count goes, the chip stays, and the empty state says what
  // is missing. The chip is the only in-place way to another playlist, which is
  // why it is the part of the header that stays - so the last case here opens it
  // and requires the playlist sheet to come up.
  for (final c in <(Size, double, GxLang)>[
    (const Size(360, 480), 1.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('an empty queue drops the count and keeps the chip at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x '
        '${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: const [],
        ),
      ));
      await tester.pumpAndSettle();

      final count = find.byKey(const ValueKey('queue-total'));
      final chip = find.byKey(const ValueKey('playlist-chip'));
      final emptyTitle = find.text(tr('Nothing queued yet.'));
      final body = find.byKey(const ValueKey('queue-body'));
      final bodyRect = body.evaluate().isEmpty ? Rect.zero : tester.getRect(body);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('empty queue ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: count '
          '${count.evaluate().isEmpty ? "dropped" : "drawn"}, chip '
          '${chip.evaluate().isEmpty ? "missing" : "drawn"}, empty state '
          '${emptyTitle.evaluate().isEmpty ? "missing" : "drawn"}, '
          'body ${bodyRect.height.toStringAsFixed(0)} tall, '
          'overflow ${overflow ?? "none"}');

      expect(count, findsNothing,
          reason: 'the count is still drawn on an empty queue');
      expect(chip, findsOneWidget,
          reason: 'the playlist chip is gone from an empty queue, so there is '
              'no way to another playlist from here');
      expect(emptyTitle, findsOneWidget,
          reason: 'the queue is empty and says nothing about it');
      expect(overflow, isNull,
          reason: 'the page overflowed with an empty queue at ${c.$2}x');

      // The thing this choice exists to protect: the chip still opens the
      // playlist switch from an empty queue.
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text(tr('Playlists')), findsWidgets,
          reason: 'tapping the chip on an empty queue opened no playlist switch');
    });
  }

  // The queue's floor. At 360x480 with 2x text the page header and the
  // now-playing strip took all but 12 pixels of the body, the queue fell below
  // its own header and drew no row at all - so there was no track to tap and no
  // row action to reach. The strip is the block that gives way: the queue keeps
  // its header plus one row at the scale in force, and the strip goes to zero.
  for (final c in <(Size, double, GxLang)>[
    (const Size(360, 480), 1.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    testWidgets('the queue keeps a row at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}', (tester) async {
      GxL10n.lang = c.$3;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            GxTrack('/m/a.mp3', 'A')..duration = const Duration(minutes: 3),
            GxTrack('/m/b.mp3', 'B')..duration = const Duration(minutes: 4),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      final body = find.byKey(const ValueKey('queue-body'));
      expect(body, findsOneWidget, reason: 'the queue panel is not drawn');
      final rows = find.descendant(of: body, matching: find.byType(ListTile));
      final strip = find.byKey(const ValueKey('now-playing-strip'));
      final bodyRect = tester.getRect(body);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('queue floor ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: body '
          '${bodyRect.top.toStringAsFixed(0)}..${bodyRect.bottom.toStringAsFixed(0)}, '
          '${rows.evaluate().length} rows, strip '
          '${strip.evaluate().isEmpty ? "given up" : "drawn"}, '
          'overflow ${overflow ?? "none"}');

      expect(rows.evaluate(), isNotEmpty,
          reason: 'the queue drew no row at the floor at ${c.$2}x, so no track '
              'and no row action is reachable');
      // At 1x there is room for both, and the strip is where the person expects
      // it; at 2x the strip is what gives way.
      if (c.$2 == 1.0) {
        expect(strip, findsOneWidget,
            reason: 'the strip gave up room it did not have to at 1x');
      } else {
        expect(strip, findsNothing,
            reason: 'the strip is still on the page while the queue is at its '
                'floor - the queue is the part that keeps a track reachable');
      }
      expect(overflow, isNull, reason: 'the page overflowed at the floor');
    });
  }
}
