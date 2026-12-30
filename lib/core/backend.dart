import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

import 'app_log.dart';

/// The only thing the engine needs from an audio library. Lets tests and
/// UI screenshots run without native libmpv.
abstract class AudioBackend {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playingStream;
  /// The file that finished, by path.
  ///
  /// It used to be a bare bool - "a file finished" - and that is not enough to
  /// tell a late completion for a track already advanced from a completion for
  /// the one now playing. The crossfade advances before the end, so the second
  /// completion is a case that exists; naming the file is what makes it
  /// answerable.
  Stream<String> get completed;
  bool get isPlaying;
  Future<void> open(String path, {bool play = true});
  Future<void> playOrPause();
  Future<void> stop();
  Future<void> seek(Duration d);

  /// Completes when the file just opened can take a seek.
  ///
  /// mpv drops a seek that arrives before it has loaded the file, and a dropped
  /// seek is invisible: the track simply starts at the beginning. The engine
  /// therefore waits on this rather than on a timer. The default says "now", so
  /// a backend with no readiness signal is not made to wait for one.
  Future<void> whenSeekable() async {}

  /// 0..130, 100 is unity.
  Future<void> setVolume(double v);
  Future<void> setSpeed(double s);
  Future<void> setFilter(String af);

  /// Raw backend option (mpv property name and value). Best effort.
  Future<void> setOption(String name, String value);

  /// A raw backend property as text, or null when it cannot be read. Used for
  /// `metadata`, which is where mpv hands back the tags it parsed.
  Future<String?> property(String name);

  /// A-B loop; null clears an end. Both null clears the loop.
  Future<void> setAbLoop(Duration? a, Duration? b);

  /// Playback errors (unreadable or unsupported file).
  Stream<String> get errors;
  Future<void> dispose();
}

class MediaKitBackend implements AudioBackend {
  /// mpv asked for its own log, at warn and above. Our summary lines say a
  /// filter failed; mpv's line says which filter and why, which is the half
  /// that was missing when a file would not play and the log could not say why.
  final Player _p = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
  );

  MediaKitBackend() {
    // mpv's own messages go to the log file as they arrive. The player's
    // error stream only carries the short form.
    unawaited(() async {
      try {
        await for (final m in _p.stream.log) {
          // write() is the log; it swallows its own failure.
          unawaited(GxAppLog.write('MPV ${m.level} ${m.prefix}: ${m.text}'));
        }
      } catch (e) {
        // The player's own log stops here for the rest of the session. That is
        // exactly the evidence a playback bug would need, so losing it is said
        // out loud in the same log it would have gone to.
        // write() is the log; it swallows its own failure.
        unawaited(GxAppLog.write('MPV log stream ended, mpv messages lost: $e'));
      }
    }());
    final platform = _p.platform;
    if (platform is NativePlayer) {
      // The closure reports its own failure below; the call itself cannot throw.
      unawaited(() async {
        try {
          await platform.setProperty('volume-max', '130');
          // A track with cover art carries the picture as an attached video
          // stream. mpv shows it by default, and with a video track in the
          // chain the player's audio filter graph fails to build: the file
          // comes up as one that could not be played, on a machine with a
          // sound card as much as on one without. The app draws its own cover
          // from the tags, so mpv is told never to show one.
          await platform.setProperty('audio-display', 'no');
          // A machine with no audio device - a build runner, a headless box -
          // has mpv refuse the audio driver and mark the file failed, so the
          // position never moves and nothing that needs a playhead can be
          // checked. GX_MPV_AO=null asks mpv for a null output, which consumes
          // the samples at the right rate and makes no sound: the clock runs.
          final ao = Platform.environment['GX_MPV_AO'];
          if (ao != null && ao.isNotEmpty) {
            await platform.setProperty('ao', ao);
            await GxAppLog.write('MPV ao=$ao (GX_MPV_AO)');
          }
        } catch (e) {
          // Without this the ceiling stays at the player's default, so the
          // volume slider tops out early. Audible, but not a failure to report.
          unawaited(GxAppLog.write('MPV volume-max not set, slider tops out '
              'at the default: $e'));
        }
      }());
    }
  }

  @override
  Stream<Duration> get position => _p.stream.position;
  @override
  Stream<Duration> get duration => _p.stream.duration;
  @override
  Stream<bool> get playingStream => _p.stream.playing;
  /// The file this backend was last asked to open, so a completion can name it.
  String? _openedPath;

  @override
  Stream<String> get completed => _p.stream.completed
      .where((done) => done)
      .map((_) => _openedPath)
      .where((path) => path != null)
      .cast<String>();
  @override
  bool get isPlaying => _p.state.playing;
  @override
  Future<void> open(String path, {bool play = true}) async {
    _openedPath = path;
    await _open(path, play: play);
  }

  Future<void> _open(String path, {bool play = true}) =>
      _p.open(Media(path), play: play);

  /// The first non-zero duration is the moment mpv has the file loaded and can
  /// take a seek. The bounded wait covers a file whose duration mpv never
  /// learns: that one gets the seek as a best attempt instead of none at all.
  @override
  Future<void> whenSeekable() async {
    if (_p.state.duration > Duration.zero) return;
    try {
      await _p.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      // Nothing to report: the caller's seek is the best attempt available.
    }
  }
  @override
  Future<void> playOrPause() => _p.playOrPause();
  @override
  Future<void> stop() => _p.stop();
  @override
  Future<void> seek(Duration d) => _p.seek(d);
  @override
  Future<void> setVolume(double v) => _p.setVolume(v);
  @override
  Future<void> setSpeed(double s) => _p.setRate(s);
  String _eqChain = '';
  bool _afApplied = false;

  /// Push the filter chain, and report whether the player took it.
  ///
  /// mpv drops a filter it does not have, so reading `af` back is the only
  /// honest answer to "did this take": a chain containing a filter this build
  /// was not compiled with leaves `af` empty, and the file then fails to play.
  /// That is how a settings switch turned into a player that would not play.
  Future<bool> _applyChain() async {
    final platform = _p.platform;
    if (platform is! NativePlayer) return true;
    final parts = [if (_eqChain.isNotEmpty) _eqChain];
    final wanted = parts.join(',');
    // Nothing to push and nothing to undo: leave `af` at the player's own
    // default instead of writing an empty chain over it. The shipped engine has
    // no filter for us to reach and refuses a chain it cannot build, so the
    // clean default is to not touch the property at all.
    if (wanted.isEmpty && !_afApplied) return true;
    // Both halves of a failure belong in the log: what we asked for, and what
    // the player did with it. Without the first, a filter error is a mystery.
    // write() is the log; it swallows its own failure.
    unawaited(GxAppLog.write('AF set: "$wanted"'));
    try {
      // `af` is a filter list, and writing it as a property string puts it
      // through mpv's own escaping: the meter's graph came back as
      // `graph=%astats=...` and mpv then failed the whole track with "Audio
      // filter initialized failed". The command path hands mpv the list as an
      // argument with nothing in between. Measured on a Windows run.
      await platform.command(['af', 'set', wanted]);
      _afApplied = wanted.isNotEmpty;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('AF set threw: $e'));
      return wanted.isEmpty;
    }
    if (wanted.isEmpty) return true;
    try {
      final got = await platform.getProperty('af');
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('AF read back: "$got"'));
      if (got.trim() != wanted.trim()) {
        // write() is the log; it swallows its own failure.
        unawaited(
          GxAppLog.write('AF NOT taken: asked "$wanted", player holds "$got"'),
        );
        // A filter the player cannot build is not a missing meter: mpv fails
        // the whole track with "Audio filter initialized failed", so the file
        // comes up as one that could not be played. Measured on a Windows run
        // with twelve tagged MP3s. When the measuring filter is the only thing
        // in the chain, it is dropped rather than the track.
        if (_eqChain.isEmpty) {
          try {
            await platform.command(['af', 'set', '']);
            unawaited(GxAppLog.write('AF cleared: the meter is off rather '
                'than a track that will not play'));
          } catch (e) {
            unawaited(GxAppLog.write('AF clear failed: $e'));
          }
        }
      }
      if (_eqChain.isNotEmpty && !got.contains('equalizer')) return false;
      return true;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('AF read back failed, so whether the player '
          'took "$wanted" is unknown and it is treated as not taken: $e'));
      return false;
    }
  }

  @override
  Future<void> setFilter(String af) async {
    _eqChain = af;
    await _applyChain();
  }

  @override
  Future<void> setOption(String name, String value) async {
    final platform = _p.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty(name, value);
      } catch (e) {
        // An option that did not apply changes how the track sounds or seeks.
        // The name is in the line because that is what a reader needs to know
        // which behaviour is missing.
        unawaited(GxAppLog.write('MPV option "$name=$value" not applied: $e'));
      }
    }
  }

  @override
  Future<String?> property(String name) async {
    final platform = _p.platform;
    if (platform is NativePlayer) {
      try {
        return await platform.getProperty(name);
      } catch (_) {
        // error carries nothing: null is the documented answer for "mpv has no
        // value here" and every caller treats a platform error as the same
        // absence, so the two cannot be told apart by anyone downstream either.
        return null;
      }
    }
    return null;
  }

  @override
  Future<void> setAbLoop(Duration? a, Duration? b) async {
    String f(Duration? d) =>
        d == null ? 'no' : (d.inMilliseconds / 1000).toStringAsFixed(3);
    await setOption('ab-loop-a', f(a));
    await setOption('ab-loop-b', f(b));
  }

  @override
  Stream<String> get errors => _p.stream.error;

  @override
  Future<void> dispose() => _p.dispose();
}

/// In-memory backend for tests and screenshots. Records what was asked.
class FakeBackend implements AudioBackend {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _done = StreamController<String>.broadcast();
  bool _isPlaying = false;
  String? opened;
  double volume = 100;
  double speed = 1.0;
  String filter = '';
  Duration lastSeek = Duration.zero;

  /// How many times the engine asked for a volume. Tests count these: a fade
  /// that writes the volume once per position tick is a storm, not a fade.
  int volumeWrites = 0;

  /// Stops, counted apart from [openLog]: a track boundary that stops the
  /// stream is a gap, and a fade must not add one.
  int stops = 0;

  /// Disposals, counted because a decoder that is never disposed is a leak the
  /// rest of the suite cannot see.
  int disposes = 0;

  /// Every seek the engine was asked for, in order. Tests assert on the count:
  /// a drag is one seek, not one per frame.
  final List<Duration> seeks = [];
  int get seekCount => seeks.length;
  final List<String> openLog = [];
  final Map<String, String> options = {};

  /// What [property] answers, so a test can hand the engine the tags mpv would
  /// have read.
  final Map<String, String> properties = {};

  /// Every property name the engine asked for, in order. A read of a property
  /// nothing publishes returns null and looks exactly like silence, so the name
  /// itself is worth asserting.
  final List<String> propertyReads = [];
  Duration? loopA, loopB;
  final _err = StreamController<String>.broadcast();
  void emitError(String m) => _err.add(m);

  /// Finish the file this backend last opened.
  void finishTrack() {
    final path = opened;
    if (path != null) _done.add(path);
  }

  /// Deliver a completion for [path] even though it is not what is open now.
  ///
  /// This is the late duplicate: the track was advanced from, and the backend
  /// reports its end afterwards. The fake has to be able to produce it or the
  /// guard that refuses it cannot be tested.
  void finishTrackLate(String path) => _done.add(path);
  void emitPosition(Duration d) => _pos.add(d);
  void emitDuration(Duration d) => _dur.add(d);

  @override
  Stream<Duration> get position => _pos.stream;
  @override
  Stream<Duration> get duration => _dur.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<String> get completed => _done.stream;
  @override
  bool get isPlaying => _isPlaying;
  /// Planted backend refusal of the open itself, not only of playback.
  ///
  /// mpv can fail the open - a file it will not parse, a device it cannot
  /// reach - and that arrives as a throw, not as a message on [errors]. A fake
  /// that could only report through the stream could not produce that state,
  /// so the engine's handling of it would be untested and the exception would
  /// leave `_play` with nothing said.
  Object? failOpen;

  @override
  Future<void> open(String path, {bool play = true}) async {
    opened = path;
    openLog.add(path);
    final refusal = failOpen;
    if (refusal != null) throw refusal;
    _isPlaying = play;
    _playing.add(play);
  }

  @override
  Future<void> playOrPause() async {
    _isPlaying = !_isPlaying;
    _playing.add(_isPlaying);
  }

  @override
  Future<void> stop() async {
    stops++;
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration d) async {
    lastSeek = d;
    seeks.add(d);
  }

  /// A test's handle on readiness: when set, [whenSeekable] waits for it. That
  /// is how a slow open is planted - the seek must not happen until it opens.
  Completer<void>? readyGate;

  @override
  Future<void> whenSeekable() async {
    final gate = readyGate;
    if (gate != null) await gate.future;
  }

  @override
  Future<void> setVolume(double v) async {
    volumeWrites++;
    volume = v;
  }

  /// Names that answer null once before they answer from [properties].
  ///
  /// The real backend can be asked before mpv has parsed the file, and an empty
  /// read is indistinguishable from a file that has nothing to say - the shape
  /// that made ReplayGain silently do nothing while every test passed
  /// (docs/MEASUREMENT_NOTES.md). A fake that always answers cannot produce
  /// that state, so the path stays untested.
  final Set<String> notYetOnce = {};

  @override
  Future<String?> property(String name) async {
    propertyReads.add(name);
    if (notYetOnce.remove(name)) return null;
    return properties[name];
  }
  @override
  Future<void> setSpeed(double s) async => speed = s;
  @override
  Future<void> setFilter(String af) async => filter = af;
  @override
  Future<void> setOption(String name, String value) async =>
      options[name] = value;
  @override
  Future<void> setAbLoop(Duration? a, Duration? b) async {
    loopA = a;
    loopB = b;
  }

  @override
  Stream<String> get errors => _err.stream;
  @override
  Future<void> dispose() async {
    disposes++;
  }
}
