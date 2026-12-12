/// What a quit spent its time on.
///
/// The person pressing the X gets nothing back until the process is gone, so
/// every millisecond on this path is a millisecond they spend wondering whether
/// the click registered. A single number for the whole exit says it is slow; it
/// does not say what is slow, and the four candidates - stopping and saving,
/// taking the tray icon down, closing the window, and the engine's teardown
/// behind the window - need separating before anything is fixed.
///
/// So the exit is timed in phases and the line goes to the app's own log, where
/// a person's machine can answer what a test on another machine cannot.
class GxQuitTrace {
  final Map<String, Duration> phases = {};

  /// Time one phase of the exit.
  Future<void> time(String phase, Future<void> Function() work) async {
    final watch = Stopwatch()..start();
    try {
      await work();
    } finally {
      watch.stop();
      phases[phase] = watch.elapsed;
    }
  }

  Duration get total =>
      phases.values.fold(Duration.zero, (sum, d) => sum + d);

  /// One line, so a log can be read without a tool: the total first, then each
  /// phase in the order it ran.
  String get line {
    final parts = phases.entries
        .map((e) => '${e.key} ${e.value.inMilliseconds} ms')
        .join(', ');
    return 'QUIT ${total.inMilliseconds} ms: $parts';
  }
}
