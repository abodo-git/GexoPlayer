import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The skip notice inside its reserved row, at 1x and at 2x.
///
/// The notice is the one line on this screen that appears and disappears, and
/// its row is reserved whether or not there is news - 20 pixels, counted as
/// fixed in the budget that sizes the cover - so the lyrics do not jump when a
/// file turns out to be missing. Reserving a row is a promise about two things
/// at once: nothing moves when the notice appears, and the notice itself fits
/// in the row it reserved. The first was the reason the row exists; the second
/// was never measured, and at 2x the line is twice as tall as the row it was
/// given.
///
/// This file found the second half missing: at 2x all three lines of the notice
/// needed 31 pixels and had 20, so the notice was cut in half on a screen whose
/// job is to say the file is gone. "Inside the row" passed the whole time,
/// because the box was exactly the row. The row now grows with the text and the
/// budget that sizes the cover counts that growth, which is what the 360x700
/// case measures.
///
/// Thresholds, named first:
///   - the notice appears when a file is skipped, and every text in it is fully
///     inside the reserved row;
///   - the cover and the lyrics do not move when it appears - the reserved
///     row's actual promise, measured by rect before and after;
///   - nothing overflows, and the notice is inside the window.
///
/// Three plants, and what each proved:
///   - the row back to a fixed 20: the two 2x cases fail with all three lines
///     cut off ("needs 31.0, has 20.0") and the 1x case still passes. This is
///     the defect the file was written for, reproduced on demand.
///   - the row collapsed when there is no news: all four cases fail on "the
///     lyrics moved when the notice appeared", which is the promise the row
///     exists for.
///   - the cover budget back to counting only the text rows: the 360x700 case
///     fails, "the cover rule gives 184.0 here with the notice showing, not
///     164.0". Without that case this plant moved nothing, because at the two
///     floors the cover is already zero and at 420x820 the width term decides.
const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  // The fourth case is the one that makes the cover budget's treatment of this
  // row measurable: at 360x700 with 2x text the cover is sized from the space
  // left, and the space left is 700 - (341 + 81) - 114 = 164 only because the
  // notice's row grew by 20 in that budget. Leave the growth out and the cover
  // takes 184, which the window does not have.
  for (final c in <(Size, double, double?)>[
    (const Size(393, 852), 1.0, null),
    (const Size(393, 852), 2.0, null),
    (const Size(360, 480), 2.0, 0.0),
    (const Size(360, 700), 2.0, 164.0),
  ]) {
    testWidgets('the skip notice fits its reserved row at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text',
        (tester) async {
      GxL10n.lang = GxLang.en;
      tester.view.physicalSize = c.$1;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = c.$2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final tick = ValueNotifier(0);
      final fake = FakeBackend();
      final engine = AudioEngine(
        backend: fake,
        onChanged: () => tick.value++,
        checkFiles: false,
      );
      final gone = GxTrack('/demo/gone.mp3', 'Gone')
        ..artist = 'Nobody'
        ..duration = const Duration(minutes: 2);
      engine.playlist.add([gone, ...demoTracks(
        cover: File('test/fixtures/cover.png').readAsBytesSync(),
      )]);
      await engine.playIndex(0);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: tick,
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(const Duration(minutes: 2)),
          palette: modernPalette,
          lyricsLoader: (_) async => GxLyrics.parse(_lrc),
        ),
      ));
      await tester.pumpAndSettle();

      final cover = find.byKey(const ValueKey('np-cover'));
      expect(cover, findsOneWidget);
      final coverBefore = tester.getRect(cover);
      final lyrics = find.textContaining('Streetlights');
      expect(lyrics, findsOneWidget);
      final lyricsBefore = tester.getRect(lyrics);

      fake.emitError('Failed to open /demo/gone.mp3');
      await tester.pumpAndSettle();

      final notice = find.byKey(const ValueKey('np-skip-notice'));
      expect(notice, findsOneWidget,
          reason: 'the notice never appeared after the file was skipped');

      final coverAfter = tester.getRect(cover);
      final lyricsAfter = tester.getRect(lyrics);
      expect(coverAfter, coverBefore,
          reason: 'the cover moved when the notice appeared: $coverBefore -> '
              '$coverAfter');
      expect(lyricsAfter, lyricsBefore,
          reason: 'the lyrics moved when the notice appeared: $lyricsBefore -> '
              '$lyricsAfter');

      // The row the notice reserved: the SizedBox that holds it.
      final slot = tester.getRect(find
          .ancestor(of: notice, matching: find.byType(SizedBox))
          .first);
      final outside = <String>[];
      final texts = find
          .descendant(of: notice, matching: find.byType(Text))
          .evaluate()
          .toList();
      final clipped = <String>[];
      for (final e in texts) {
        final r = tester.getRect(find.byWidget(e.widget));
        if (r.height <= 0) continue;
        // A text can sit inside the row and still be cut in half: the box is
        // what the row allows, not what the line needs. Compare the two.
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          clipped.add('"${(e.widget as Text).data}" needs '
              '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
        }
        if (r.top < slot.top - 0.5 ||
            r.bottom > slot.bottom + 0.5 ||
            r.left < slot.left - 0.5 ||
            r.right > slot.right + 0.5) {
          outside.add('"${(e.widget as Text).data}" '
              '${r.top.toStringAsFixed(1)}..${r.bottom.toStringAsFixed(1)} '
              'in a row ${slot.top.toStringAsFixed(1)}..'
              '${slot.bottom.toStringAsFixed(1)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('skip notice ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: row ${slot.height.toStringAsFixed(1)} tall, '
          '${texts.length} texts, ${outside.length} outside the row, '
          'overflow ${overflow ?? "none"}');

      expect(texts, isNotEmpty, reason: 'the notice drew no text');
      if (c.$3 != null) {
        final shown = tester.getSize(cover);
        expect(shown.width, closeTo(c.$3!, 0.5),
            reason: 'the cover rule gives ${shown.width} here with the notice '
                'showing, not ${c.$3}');
      }
      expect(clipped, isEmpty,
          reason: 'these lines are cut off by the row they sit in: '
              '${clipped.join("; ")}');
      expect(outside, isEmpty,
          reason: 'these texts are outside the row the notice reserved: '
              '${outside.join("; ")}');
      expect(overflow, isNull,
          reason: 'the now playing page overflowed with the notice showing at '
              '${c.$2}x');
    });
  }
}
