import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'app_log.dart';

/// The only thing the engine needs from an audio library. Lets tests and
/// UI screenshots run without native libmpv.
abstract class AudioBackend {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playingStream;
  Stream<bool> get completed;
  bool get isPlaying;
  Future<void> open(String path, {bool play = true});
  Future<void> playOrPause();
  Future<void> stop();
  Future<void> seek(Duration d);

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

  /// Turn the loudness probe on or off. Off by default so the normal audio
  /// path is untouched.
  /// Returns false when the engine refused: a meter that cannot measure must
  /// not be able to break playback, so a chain the player cannot honour is
  /// rolled back and reported rather than left in place.
  Future<bool> setLevelMeter(bool on);

  /// Current output peak level, 0..1 (from dB, -60 dB or lower is 0), or
  /// null when the meter is off or the backend cannot measure it.
  Future<double?> level();

  /// Playback errors (unreadable or unsupported file).
  Stream<String> get errors;
  Future<void> dispose();
}

/// dB (peak) to 0..1 for the meter. -60 dB and below, or non-numbers such
/// as "-inf", are silence.
double? gxDbToLevel(String? raw) {
  if (raw == null) return null;
  final t = raw.trim();
  if (t.isEmpty) return null;
  if (t.contains('inf')) return 0.0;
  final db = double.tryParse(t);
  if (db == null || db.isNaN) return null;
  return ((db + 60) / 60).clamp(0.0, 1.0).toDouble();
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
          unawaited(GxAppLog.write('MPV ${m.level} ${m.prefix}: ${m.text}'));
        }
      } catch (_) {}
    }());
    final platform = _p.platform;
    if (platform is NativePlayer) {
      unawaited(() async {
        try {
          await platform.setProperty('volume-max', '130');
        } catch (_) {}
      }());
    }
  }

  @override
  Stream<Duration> get position => _p.stream.position;
  @override
  Stream<Duration> get duration => _p.stream.duration;
  @override
  Stream<bool> get playingStream => _p.stream.playing;
  @override
  Stream<bool> get completed => _p.stream.completed;
  @override
  bool get isPlaying => _p.state.playing;
  @override
  Future<void> open(String path, {bool play = true}) =>
      _p.open(Media(path), play: play);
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
  bool _meter = false;

  /// Push the filter chain, and report whether the player took it.
  ///
  /// mpv drops a filter it does not have, so reading `af` back is the only
  /// honest answer to "did this take": a chain containing a filter this build
  /// was not compiled with leaves `af` empty, and the file then fails to play.
  /// That is how a settings switch turned into a player that would not play.
  Future<bool> _applyChain() async {
    final platform = _p.platform;
    if (platform is! NativePlayer) return true;
    final parts = [
      if (_eqChain.isNotEmpty) _eqChain,
      if (_meter) '@gxlvl:lavfi=[astats=metadata=1:reset=1:length=0.05]',
    ];
    final wanted = parts.join(',');
    // Both halves of a failure belong in the log: what we asked for, and what
    // the player did with it. Without the first, a filter error is a mystery.
    unawaited(GxAppLog.write('AF set: "$wanted"'));
    try {
      await platform.setProperty('af', wanted);
    } catch (e) {
      unawaited(GxAppLog.write('AF set threw: $e'));
      return wanted.isEmpty;
    }
    if (wanted.isEmpty) return true;
    try {
      final got = await platform.getProperty('af');
      unawaited(GxAppLog.write('AF read back: "$got"'));
      if (got.trim() != wanted.trim()) {
        unawaited(GxAppLog.write(
          'AF NOT taken: asked "$wanted", player holds "$got"',
        ));
      }
      if (_meter && !got.contains('gxlvl')) return false;
      if (_eqChain.isNotEmpty && !got.contains('equalizer')) return false;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setFilter(String af) async {
    _eqChain = af;
    await _applyChain();
  }

  @override
  Future<bool> setLevelMeter(bool on) async {
    if (_meter == on) return true;
    final was = _meter;
    _meter = on;
    if (await _applyChain()) return true;
    // Put the chain back to what the player can honour, and let the caller say
    // no. The track that is playing is left alone either way.
    _meter = was;
    await _applyChain();
    return false;
  }

  @override
  Future<double?> level() async {
    if (!_meter) return null;
    final platform = _p.platform;
    if (platform is! NativePlayer) return null;
    try {
      final raw = await platform.getProperty(
        'af-metadata/gxlvl/lavfi.astats.Overall.Peak_level',
      );
      return gxDbToLevel(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setOption(String name, String value) async {
    final platform = _p.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty(name, value);
      } catch (_) {}
    }
  }

  @override
  Future<String?> property(String name) async {
    final platform = _p.platform;
    if (platform is NativePlayer) {
      try {
        return await platform.getProperty(name);
      } catch (_) {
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
  final _done = StreamController<bool>.broadcast();
  bool _isPlaying = false;
  String? opened;
  double volume = 100;
  double speed = 1.0;
  String filter = '';
  Duration lastSeek = Duration.zero;

  /// Every seek the engine was asked for, in order. Tests assert on the count:
  /// a drag is one seek, not one per frame.
  final List<Duration> seeks = [];
  int get seekCount => seeks.length;
  final List<String> openLog = [];
  final Map<String, String> options = {};

  /// What [property] answers, so a test can hand the engine the tags mpv would
  /// have read.
  final Map<String, String> properties = {};
  Duration? loopA, loopB;
  final _err = StreamController<String>.broadcast();
  void emitError(String m) => _err.add(m);

  void finishTrack() => _done.add(true);
  void emitPosition(Duration d) => _pos.add(d);
  void emitDuration(Duration d) => _dur.add(d);

  @override
  Stream<Duration> get position => _pos.stream;
  @override
  Stream<Duration> get duration => _dur.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<bool> get completed => _done.stream;
  @override
  bool get isPlaying => _isPlaying;
  @override
  Future<void> open(String path, {bool play = true}) async {
    opened = path;
    openLog.add(path);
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
    _isPlaying = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration d) async {
    lastSeek = d;
    seeks.add(d);
  }

  @override
  Future<void> setVolume(double v) async => volume = v;

  @override
  Future<String?> property(String name) async => properties[name];
  @override
  Future<void> setSpeed(double s) async => speed = s;
  @override
  Future<void> setFilter(String af) async => filter = af;
  bool meterOn = false;
  double? nextLevel;
  /// Whether this fake's player can honour the meter chain. A test sets it to
  /// false to reproduce a build without the filter.
  bool meterAvailable = true;
  @override
  Future<bool> setLevelMeter(bool on) async {
    if (on && !meterAvailable) return false;
    meterOn = on;
    return true;
  }
  @override
  Future<double?> level() async => meterOn ? nextLevel : null;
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
  Future<void> dispose() async {}
}
