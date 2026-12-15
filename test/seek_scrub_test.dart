import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/seek_slider.dart';

import 'support.dart';

/// A drag used to seek on every tick of `onChanged`: dozens of seeks per
/// gesture, and a readout that kept showing the engine's old position while
/// the thumb was somewhere else. These tests pin the gesture down: one seek,
/// at the value under the thumb, and a readout that previews it.
void main() {
  setUpAll(loadTestFonts);

  // The harness paints a preview readout red and a plain one blue, the way the
  // real screens tint a destination, so a test can tell them apart by colour.
  const previewColor = Color(0xFFFF0000);
  const plainColor = Color(0xFF0000FF);

  List<String> labels(WidgetTester tester, {bool preview = false}) => tester
      .widgetList<Text>(find.byType(Text))
      .where((t) => t.style?.color == (preview ? previewColor : plainColor))
      .map((t) => t.data)
      .whereType<String>()
      .toList();

  /// Every "m:ss" on screen, in tree order.
  List<String> timeLabels(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data)
      .whereType<String>()
      .where((s) => RegExp(r'^-?\d+:\d\d$').hasMatch(s))
      .toList();

  int secondsOf(String label) {
    final neg = label.startsWith('-');
    final parts = label.replaceAll('-', '').split(':').map(int.parse).toList();
    final s = parts.fold<int>(0, (a, b) => a * 60 + b);
    return neg ? -s : s;
  }

  /// Drives a GxSeekSlider on its own so the position can be changed
  /// underneath a live drag, which is what the engine does.
  Widget harness({
    required Duration position,
    required Duration duration,
    required ValueChanged<Duration> onSeek,
    String? trackPath,
    bool showRemaining = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: GxSeekSlider(
              trackPath: trackPath,
              position: position,
              duration: duration,
              showRemaining: showRemaining,
              onSeek: onSeek,
              label: (text, preview) => Text(
                text,
                style: TextStyle(color: preview ? previewColor : plainColor),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<TestGesture> dragSlider(
    WidgetTester tester,
    List<double> fractions, {
    bool release = true,
  }) async {
    final rect = tester.getRect(find.byType(Slider));
    Offset at(double f) => Offset(rect.left + rect.width * f, rect.center.dy);
    final g = await tester.startGesture(at(fractions.first));
    await tester.pump();
    for (final f in fractions.skip(1)) {
      await g.moveTo(at(f));
      await tester.pump();
    }
    if (release) {
      await g.up();
      await tester.pump();
    }
    return g;
  }

  testWidgets('a drag seeks once, at the value the thumb ends on', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: const Duration(minutes: 4),
        onSeek: seeks.add,
      ),
    );
    await dragSlider(tester, [0.1, 0.25, 0.4, 0.55, 0.7]);
    expect(seeks.length, 1, reason: 'one seek per gesture, not one per tick');
    // 70% of four minutes; slider travel is not perfectly linear in the track.
    expect(seeks.single.inSeconds, closeTo(168, 14));
  });

  testWidgets('nothing is sought while the finger is still down', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: const Duration(minutes: 4),
        onSeek: seeks.add,
      ),
    );
    await dragSlider(tester, [0.1, 0.5], release: false);
    expect(seeks, isEmpty);
    expect(labels(tester, preview: true), contains('2:00'));
  });

  testWidgets('the readout previews the destination mid-drag', (tester) async {
    await tester.pumpWidget(
      harness(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    expect(labels(tester), contains('0:10'));
    await dragSlider(tester, [0.25, 0.5], release: false);
    // 2:00, marked as a preview, and the engine's 0:10 is gone from the left.
    expect(labels(tester, preview: true), contains('2:00'));
    expect(labels(tester), isNot(contains('0:10')));
  });

  testWidgets('the engine position cannot move the thumb during a drag', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    await dragSlider(tester, [0.1, 0.5], release: false);
    final held = tester.widget<Slider>(find.byType(Slider)).value;
    // The position stream keeps ticking under the finger.
    for (final s in [1, 2, 3]) {
      await tester.pumpWidget(
        harness(
          position: Duration(seconds: s),
          duration: const Duration(minutes: 4),
          onSeek: (_) {},
        ),
      );
    }
    expect(tester.widget<Slider>(find.byType(Slider)).value, held);
  });

  testWidgets('after release the thumb stays put until the engine arrives', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    await dragSlider(tester, [0.1, 0.5]);
    final landed = tester.widget<Slider>(find.byType(Slider)).value;
    // The engine still reports the old position for a frame or two. Without
    // the hold the thumb flicks back to where the drag started.
    await tester.pumpWidget(
      harness(
        position: const Duration(seconds: 1),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    expect(tester.widget<Slider>(find.byType(Slider)).value, landed);
    // It arrives: the hold lets go and the thumb follows the engine again.
    await tester.pumpWidget(
      harness(
        position: Duration(milliseconds: landed.round()),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    await tester.pumpWidget(
      harness(
        position:
            Duration(milliseconds: landed.round()) + const Duration(seconds: 5),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      greaterThan(landed + 1000),
    );
  });

  testWidgets('a pointer cancellation does not commit the seek', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(harness(
      position: const Duration(seconds: 6),
      duration: const Duration(minutes: 4),
      onSeek: seeks.add,
    ));
    final gesture = await dragSlider(tester, [0.1, 0.5], release: false);
    expect(labels(tester, preview: true), contains('2:00'));
    await gesture.cancel();
    await tester.pump();
    expect(seeks, isEmpty);
    expect(labels(tester, preview: true), isEmpty);
    expect(labels(tester), contains('0:06'));

    await dragSlider(tester, [0.25, 0.5]);
    expect(seeks, hasLength(1));
  });

  testWidgets('a track change cancels an unfinished drag', (tester) async {
    final seeks = <Duration>[];
    const length = Duration(minutes: 4);
    await tester.pumpWidget(harness(
      trackPath: '/music/first.mp3',
      position: Duration.zero,
      duration: length,
      onSeek: seeks.add,
    ));
    final gesture = await dragSlider(tester, [0.1, 0.5], release: false);
    expect(labels(tester, preview: true), contains('2:00'));

    await tester.pumpWidget(harness(
      trackPath: '/music/second.mp3',
      position: const Duration(seconds: 1),
      duration: length,
      onSeek: seeks.add,
    ));
    final rect = tester.getRect(find.byType(Slider));
    await gesture.moveTo(Offset(rect.left + rect.width * 0.75, rect.center.dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(seeks, isEmpty, reason: 'an old drag must not seek the new track');
    expect(labels(tester, preview: true), isEmpty);
    expect(labels(tester), contains('0:01'));

    await dragSlider(tester, [0.25, 0.5]);
    expect(seeks, hasLength(1), reason: 'a new drag can seek the new track');
  });

  testWidgets('the held seek clears when another track has the same length', (
    tester,
  ) async {
    const length = Duration(minutes: 4);
    await tester.pumpWidget(harness(
      trackPath: '/music/first.mp3',
      position: Duration.zero,
      duration: length,
      onSeek: (_) {},
    ));
    await dragSlider(tester, [0.1, 0.5]);
    expect(labels(tester), contains('2:00'));
    await tester.pumpWidget(harness(
      trackPath: '/music/second.mp3',
      position: const Duration(seconds: 1),
      duration: length,
      onSeek: (_) {},
    ));
    expect(labels(tester), contains('0:01'));
    expect(labels(tester), isNot(contains('2:00')));
  });

  testWidgets('a hold that never lands expires instead of lying', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    await dragSlider(tester, [0.1, 0.5]);
    final landed = tester.widget<Slider>(find.byType(Slider)).value;
    await tester.pumpWidget(
      harness(
        position: const Duration(seconds: 1),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    expect(tester.widget<Slider>(find.byType(Slider)).value, landed);
    await tester.pump(GxSeekSliderState.holdFor + const Duration(seconds: 1));
    await tester.pumpWidget(
      harness(
        position: const Duration(seconds: 2),
        duration: const Duration(minutes: 4),
        onSeek: (_) {},
      ),
    );
    expect(tester.widget<Slider>(find.byType(Slider)).value, lessThan(landed));
  });

  testWidgets('an unknown duration leaves no thumb to move and no seek', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      harness(
        position: Duration.zero,
        duration: Duration.zero,
        onSeek: seeks.add,
      ),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChanged, isNull);
    expect(slider.onChangeStart, isNull);
    expect(slider.value, 0);
    await dragSlider(tester, [0.2, 0.8]);
    expect(seeks, isEmpty);
  });

  testWidgets('the player seeks once per drag, through the shared control', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final fake = FakeBackend();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: fake,
          persist: false,
          initialTracks: [
            GxTrack('/m/0.mp3', 'One')
              ..duration = const Duration(minutes: 3)
              ..metaLoaded = true,
          ],
        ),
      ),
    );
    await tester.pump();
    fake.emitDuration(const Duration(minutes: 3));
    // The duration arrives on a broadcast stream: one microtask, one frame.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final slider = find.byKey(const ValueKey('seek-slider'));
    expect(slider, findsOneWidget);
    final rect = tester.getRect(slider);
    Offset at(double f) => Offset(rect.left + rect.width * f, rect.center.dy);
    final g = await tester.startGesture(at(0.2));
    await tester.pump();
    for (final f in [0.3, 0.45, 0.6, 0.75]) {
      await g.moveTo(at(f));
      await tester.pump();
    }
    expect(fake.seekCount, 0, reason: 'a drag must not scrub the engine');
    // The left readout shows the destination, not the engine's 0:00, and the
    // release seeks to exactly that value.
    final midDrag = timeLabels(tester)
        .where((s) => s != '0:00' && s != '3:00')
        .toList();
    expect(midDrag, hasLength(1), reason: 'the destination, once');
    final destination = secondsOf(midDrag.single);
    await g.up();
    await tester.pump();
    expect(fake.seekCount, 1);
    expect(fake.lastSeek.inSeconds, closeTo(destination, 1));
  });
}
