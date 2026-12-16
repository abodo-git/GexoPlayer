import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The up-next line on the now-playing page, at 1x and at 2x.
///
/// The line is one row of small text between the level strip and the lyrics, and
/// its height is counted as text in the budget that sizes the cover. At 2x it is
/// twice as tall, and it sits between two other rows with no room to spare: a
/// line given less height than it needs is cut, and one that outgrows its slot
/// paints over the strip above it.
///
/// Thresholds, named first, in every case:
///   - the line is drawn, and its box gives it the height the text needs;
///   - it is inside the window and does not overlap the level strip above it;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 360x480 at 1x and 2x, 420x820 at 2x and 280x700 at 2x: the line is
/// 24 tall at 1x and 39 at 2x, nothing is cut, it sits 12 pixels below the level
/// strip in every case, and it is inside the window. So at the sizes the app
/// allows the line has the room it needs, and this is a guard.
///
/// One plant: the line given a fixed 20 height, which is what a row that does not
/// follow the text looks like. All four cases fail - "Up next · needs 31.0, has
/// 12.0" at 2x and "needs 16.0, has 12.0" at 1x, the same shape as the skip
/// notice defect.
Future<void> open(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final engine = AudioEngine(
    backend: FakeBackend(),
    onChanged: () {},
    checkFiles: false,
  );
  engine.playlist.add(demoTracks(
    cover: File('test/fixtures/cover.png').readAsBytesSync(),
  ));
  await engine.playIndex(0);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: NowPlayingPage(
      engine: engine,
      changes: ValueNotifier(0),
      position: ValueNotifier(const Duration(seconds: 65)),
      duration: ValueNotifier(const Duration(minutes: 3, seconds: 41)),
      palette: modernPalette,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(360, 480), 1.0),
    (const Size(360, 480), 2.0),
    (const Size(420, 820), 2.0),
    (const Size(280, 700), 2.0),
  ]) {
    testWidgets('the up-next line fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await open(tester, c.$1, c.$2);

      final line = find.byKey(const ValueKey('np-next-line'));
      expect(line, findsOneWidget, reason: 'the up-next line is not drawn');
      final lineRect = tester.getRect(line);
      final window = Offset.zero & c.$1;

      final clipped = <String>[];
      for (final e in find
          .descendant(of: line, matching: find.byType(Text))
          .evaluate()) {
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          clipped.add('"${(e.widget as Text).data}" needs '
              '${need.toStringAsFixed(1)}, has ${rb.size.height.toStringAsFixed(1)}');
        }
      }

      final strip = find.byKey(const ValueKey('np-level'));
      final stripRect =
          strip.evaluate().isEmpty ? null : tester.getRect(strip);
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('up-next ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'line ${lineRect.width.toStringAsFixed(0)}x'
          '${lineRect.height.toStringAsFixed(1)} at y '
          '${lineRect.top.toStringAsFixed(0)}..'
          '${lineRect.bottom.toStringAsFixed(0)}, strip '
          '${stripRect == null ? "none" : '${stripRect.top.toStringAsFixed(0)}..'
              '${stripRect.bottom.toStringAsFixed(0)}'}, '
          '${clipped.length} clipped, overflow ${overflow ?? "none"}');

      expect(clipped, isEmpty,
          reason: 'these lines are cut off: ${clipped.join("; ")}');
      expect(lineRect.left, greaterThanOrEqualTo(window.left - 0.5));
      expect(lineRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the line is wider than the window');
      expect(lineRect.top, greaterThanOrEqualTo(window.top - 0.5));
      expect(lineRect.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the line is outside the window');
      if (stripRect != null) {
        expect(lineRect.overlaps(stripRect), isFalse,
            reason: 'the up-next line overlaps the level strip: $lineRect '
                'against $stripRect');
      }
      expect(overflow, isNull, reason: 'the page overflowed at ${c.$2}x');
    });
  }
}
