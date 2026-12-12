import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/quit_timing.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/tray.dart';

/// How long the close button takes, and what it is spending the time on.
///
/// He reported it: pressing the X takes a long time to close GexoPlayer on
/// Windows 10, always, with playback stopped as well. A single number for the
/// exit would say "slow" and nothing else, so the exit is timed in phases and
/// this file holds the in-process ones to a threshold.
///
/// The threshold, named before any number is read: 250 ms for the whole
/// in-process path - stop and save, take the tray icon down, close the window.
/// 250 because a click that answers within a quarter of a second reads as
/// instant, and because everything this path does is either a local call or a
/// request to the platform: nothing here has a reason to touch a disk or wait
/// for a device. Anything above it has to be explained by a phase.
///
/// The engine's own teardown runs behind the window and cannot be timed from
/// here at all; that is what the QUIT line in the app log is for, and it is
/// why the trace exists rather than a single stopwatch around the whole quit.
const int kQuitBudgetMs = 250;

/// A tray that takes a known time to go away, for the plant.
class SlowTrayIcon extends FakeTrayIcon {
  SlowTrayIcon(this.delay);
  final Duration delay;

  @override
  Future<void> dispose() async {
    await Future<void>.delayed(delay);
    await super.dispose();
  }
}

void main() {
  tearDown(() => GxL10n.lang = GxLang.en);

  test('the quit path stays inside the budget and names its phases', () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    c.beforeQuit = () async {};

    final trace = await c.quit();
    // ignore: avoid_print
    print('quit: ${trace.line}');

    expect(trace.phases.keys,
        containsAll(['stop and save', 'tray icon', 'window']),
        reason: 'the exit did not time all of its phases, so a slow one could '
            'not be named');
    expect(trace.total.inMilliseconds, lessThan(kQuitBudgetMs),
        reason: 'the in-process quit took ${trace.total.inMilliseconds} ms, '
            'over the $kQuitBudgetMs ms budget: ${trace.line}');
    // The quit still did its job.
    expect(tray.disposed, isTrue);
    expect(window.quits, 1);
  });

  test('a slow phase is named and the budget catches it', () async {
    // The plant. A tray that takes 400 ms to go away must push the total over
    // the budget and the trace must say which phase it was. If this ever
    // passes, the budget above is not measuring anything.
    final tray = SlowTrayIcon(const Duration(milliseconds: 400));
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    c.beforeQuit = () async {};

    final trace = await c.quit();
    // ignore: avoid_print
    print('quit plant: ${trace.line}');

    expect(trace.total.inMilliseconds, greaterThanOrEqualTo(kQuitBudgetMs),
        reason: 'a 400 ms tray disposal did not move the total: ${trace.line}');
    expect(trace.phases['tray icon']!.inMilliseconds,
        greaterThanOrEqualTo(400),
        reason: 'the trace did not put the delay in the phase that caused it: '
            '${trace.line}');
  });

  test('the trace line reads as a total and its parts', () {
    // A log line nobody can read is not a measurement. This pins the shape the
    // person's log will have, because that line is the whole point of the
    // class on a machine that is not this one.
    final t = GxQuitTrace();
    expect(t.line, startsWith('QUIT 0 ms:'));
    final line = GxQuitTrace()
      ..phases['stop and save'] = const Duration(milliseconds: 3)
      ..phases['tray icon'] = const Duration(milliseconds: 120)
      ..phases['window'] = const Duration(milliseconds: 7);
    expect(line.line,
        'QUIT 130 ms: stop and save 3 ms, tray icon 120 ms, window 7 ms');
  });
}
