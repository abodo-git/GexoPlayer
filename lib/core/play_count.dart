import 'audio_engine.dart';
import 'library.dart';

/// What counts as a play, in code.
///
/// The definition lives in `docs/PLAY_COUNTS.md`; this class only decides when
/// the rule has been met. It counts nothing itself - it answers "is this start
/// now a play?", once per start, so the library records the number and the
/// history in one place.
class GxPlayCounter {
  /// A play is 30 seconds in, or half the track, whichever comes first.
  static const minSeconds = 30;

  String? _path;

  /// How far the current start has to get before it is a play.
  Duration _threshold = const Duration(seconds: minSeconds);

  /// The start already counted, so a resume does not count again.
  bool _counted = false;

  /// The track that just started. Nothing is counted yet: a play is not a
  /// start.
  void started(String path, {Duration? length}) {
    _path = path;
    _counted = false;
    _threshold = const Duration(seconds: minSeconds);
    if (length != null) learnedLength(path, length);
  }

  /// A length can arrive after the start. It changes the threshold, not the
  /// identity or whether this play has already been counted.
  void learnedLength(String path, Duration length) {
    if (path != _path || length <= Duration.zero || _counted) return;
    final half = Duration(microseconds: length.inMicroseconds ~/ 2);
    const cap = Duration(seconds: minSeconds);
    _threshold = half < cap ? half : cap;
  }

  /// A position update. True exactly once per start, the first time the rule is
  /// met.
  bool tick(String path, Duration position) {
    if (_counted || path != _path) return false;
    if (position < _threshold) return false;
    _counted = true;
    return true;
  }

  /// The track reached its end. A track that finished was listened to, whatever
  /// the threshold said.
  bool finished(String path) {
    if (_counted || path != _path) return false;
    _counted = true;
    return true;
  }

  /// The start that has already been counted, for tests and for the screens
  /// that want to know without asking again.
  bool get counted => _counted;

  Duration get threshold => _threshold;
}

/// Wire the rule to an engine and a library.
///
/// This is the page's job, kept here so it can be tested without a widget: the
/// page calls it once and does not repeat the rule anywhere else. Read the
/// current library when recording a play: a load can replace the startup copy.
void bindPlayCounting(
  AudioEngine engine,
  GxLibrary Function() currentLibrary,
  GxPlayCounter counter, {
  void Function()? onChanged,
}) {
  engine.onTrackStarted = (t) {
    // This only arms the counter. The library changes when a play qualifies.
    counter.started(t.path, length: t.duration);
  };
  engine.onTrackCompleted = (t) {
    if (counter.finished(t.path)) {
      currentLibrary().played(t.path);
      onChanged?.call();
    }
  };
  // Not cancelled, and this is the reason: the counter is wired once for the
  // life of the app and the engine lives exactly as long. A page's subscription
  // is the other case - see test/page_subscription_lifetime_test.dart.
  engine.duration.listen((d) {
    final t = engine.playlist.current;
    if (t != null) counter.learnedLength(t.path, d);
  });
  engine.position.listen((d) {
    final t = engine.playlist.current;
    if (t == null) return;
    if (counter.tick(t.path, d)) {
      currentLibrary().played(t.path);
      onChanged?.call();
    }
  });
}
