import 'dart:async';

import 'package:clock/clock.dart';

import 'async_guard.dart';

/// Counts down and calls [onFire] once. Pure Dart; tested with fakeAsync.
///
/// The last [fade] of the countdown is handed to [onFade] as a fraction from 1
/// down to 0, so the sound can be taken down rather than cut. A player that
/// stops dead at full volume in a dark room is a player that wakes someone up,
/// and the whole point of the timer is that it runs while nobody is looking.
///
/// Two things the fade has to get right, both of them about leaving the player
/// as it was found: the volume goes back to the user's level once the timer has
/// fired (otherwise the next play is silent and looks like a broken app), and a
/// cancelled timer puts it back at once (otherwise the player stays damped until
/// someone touches the volume).
class GxSleepTimer {
  final FutureOr<void> Function() onFire;
  final void Function()? onTick;

  /// How much of the countdown is spent fading. Zero means no fade at all, and
  /// [onFade] is then never called.
  final Duration fade;
  final void Function(double fraction)? onFade;

  Timer? _timer;
  DateTime? _end;
  final DateTime Function() _now;
  double _lastFraction = 1.0;
  int _cycle = 0;

  GxSleepTimer({
    required this.onFire,
    this.onTick,
    this.fade = Duration.zero,
    this.onFade,
    DateTime Function()? now,
  }) : _now = now ?? (() => clock.now());

  bool get active => _timer != null;

  Duration? get remaining {
    if (_end == null) return null;
    final r = _end!.difference(_now());
    return r.isNegative ? Duration.zero : r;
  }

  void start(Duration d) {
    cancel();
    _end = _now().add(d);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final r = remaining!;
      if (r <= Duration.zero) {
        _ramp(Duration.zero);
        _stopTimer();
        gxUnawaited(_finish(_cycle), 'SLEEP timer pause');
        return;
      }
      _ramp(r);
      onTick?.call();
    });
  }

  Future<void> _finish(int cycle) async {
    try {
      await onFire();
    } finally {
      // Wait for the pause, not just the call that requests it. A cancelled
      // or replaced timer already restored the old fade and owns its own.
      if (cycle == _cycle) {
        _resetFade();
        onTick?.call();
      }
    }
  }

  /// Hand the fraction down, and only when it moved: a volume write every
  /// second for an hour-long timer is work nobody asked for.
  void _ramp(Duration r) {
    final cb = onFade;
    if (cb == null || fade <= Duration.zero) return;
    final f = r >= fade
        ? 1.0
        : (r.inMilliseconds / fade.inMilliseconds).clamp(0.0, 1.0);
    if ((f - _lastFraction).abs() < 0.0001) return;
    _lastFraction = f;
    cb(f);
  }

  void _resetFade() {
    if (_lastFraction == 1.0) return;
    _lastFraction = 1.0;
    onFade?.call(1.0);
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _end = null;
  }

  void cancel() {
    _cycle++;
    _stopTimer();
    _resetFade();
  }
}
