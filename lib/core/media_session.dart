import 'dart:async';

import 'audio_engine.dart';
import 'track.dart';

/// What the OS can ask the player to do (notification, lock screen,
/// headset buttons, Bluetooth).
class GxSessionCommands {
  Future<void> Function() play = () async {};
  Future<void> Function() pause = () async {};
  Future<void> Function() next = () async {};
  Future<void> Function() previous = () async {};
  Future<void> Function() stop = () async {};
  Future<void> Function(Duration) seek = (_) async {};
}

/// Platform side of the media session. Implemented with audio_service on
/// Android and by [FakeSessionPort] in tests.
abstract class MediaSessionPort {
  GxSessionCommands get commands;
  Future<void> publish({
    required GxTrack? track,
    required bool playing,
    required Duration position,
    required double speed,
    required bool canNext,
    required bool canPrevious,
    required bool completed,
  });
  Future<void> dispose();
}

class FakeSessionPort implements MediaSessionPort {
  @override
  final GxSessionCommands commands = GxSessionCommands();
  final List<Map<String, Object?>> published = [];
  Map<String, Object?> get last => published.last;

  @override
  Future<void> publish({
    required GxTrack? track,
    required bool playing,
    required Duration position,
    required double speed,
    required bool canNext,
    required bool canPrevious,
    required bool completed,
  }) async {
    published.add({
      'track': track?.path,
      'title': track?.title,
      'artist': track?.artist,
      'playing': playing,
      'position': position,
      'speed': speed,
      'canNext': canNext,
      'canPrevious': canPrevious,
      'completed': completed,
    });
  }

  @override
  Future<void> dispose() async {}
}

/// Connects the engine to a [MediaSessionPort]: OS commands drive the
/// engine, engine changes are published to the OS only when something the
/// OS cares about changed (track, play state, speed, a seek).
class GxSessionBinder {
  final AudioEngine engine;
  final MediaSessionPort port;
  final DateTime Function() _now;

  Duration _pos = Duration.zero;
  StreamSubscription<Duration>? _sub;

  String? _track;
  bool? _playing;
  double? _speed;
  bool? _canNext, _canPrev;
  bool? _completed;
  Duration _pubPos = Duration.zero;
  DateTime _pubAt = DateTime.fromMillisecondsSinceEpoch(0);

  GxSessionBinder(this.engine, this.port, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    final c = port.commands;
    c.play = () async {
      if (!engine.playing) await engine.toggle();
    };
    c.pause = () async {
      if (engine.playing) await engine.toggle();
    };
    c.next = engine.next;
    c.previous = engine.previous;
    c.seek = engine.seek;
    c.stop = () async {
      if (engine.playing) await engine.toggle();
      await engine.seek(Duration.zero);
    };
    _sub = engine.position.listen((d) => _pos = d);
  }

  /// Call from the engine's change notification. Cheap when nothing changed.
  Future<void> sync() async {
    final pl = engine.playlist;
    final t = pl.current;
    final canNext = pl.tracks.length > 1;
    final canPrev = pl.tracks.length > 1;
    final expected =
        _pubPos +
        (_playing == true
            ? _now().difference(_pubAt) * (_speed ?? 1.0)
            : Duration.zero);
    final jumped = (_pos - expected).abs() > const Duration(milliseconds: 1500);
    final changed =
        t?.path != _track ||
        engine.playing != _playing ||
        engine.speed != _speed ||
        canNext != _canNext ||
        canPrev != _canPrev ||
        engine.ended != _completed ||
        jumped;
    if (!changed) return;
    _track = t?.path;
    _playing = engine.playing;
    _speed = engine.speed;
    _canNext = canNext;
    _canPrev = canPrev;
    _completed = engine.ended;
    _pubPos = _pos;
    _pubAt = _now();
    await port.publish(
      track: t,
      playing: engine.playing,
      position: _pos,
      speed: engine.speed,
      canNext: canNext,
      canPrevious: canPrev,
      completed: engine.ended,
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    await port.dispose();
  }
}
