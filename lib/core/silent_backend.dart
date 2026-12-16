import 'dart:async';

import 'backend.dart';

/// A backend with no audio device behind it.
///
/// It exists to answer one question: how long does the app take to close when
/// no audio device was ever opened. The player reports a close that varies
/// between one and three seconds, and every phase the app can time says zero -
/// so the candidates left are the window teardown and a native device release
/// that happens behind it, where Dart cannot see it. Launching with this
/// backend removes the second candidate entirely: same window, same teardown,
/// no device.
///
/// It is a launch flag (`--no-audio`), not a shipping mode: a player with no
/// sound is not a player, and nothing offers it in the interface.
class GxSilentBackend implements AudioBackend {
  final _position = const Stream<Duration>.empty();
  final _duration = const Stream<Duration>.empty();
  final _playing = const Stream<bool>.empty();
  final _completed = const Stream<String>.empty();
  final _errors = const Stream<String>.empty();

  @override
  Stream<Duration> get position => _position;

  @override
  Stream<Duration> get duration => _duration;

  @override
  Stream<bool> get playingStream => _playing;

  @override
  Stream<String> get completed => _completed;

  @override
  Stream<String> get errors => _errors;

  @override
  bool get isPlaying => false;

  @override
  Future<void> open(String path, {bool play = true}) async {}

  @override
  Future<void> playOrPause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration d) async {}

  @override
  Future<void> whenSeekable() async {}

  @override
  Future<void> setVolume(double v) async {}

  @override
  Future<void> setSpeed(double s) async {}

  @override
  Future<void> setFilter(String af) async {}

  @override
  Future<void> setOption(String name, String value) async {}

  @override
  Future<String?> property(String name) async => null;

  @override
  Future<void> setAbLoop(Duration? a, Duration? b) async {}

  @override
  Future<void> dispose() async {}
}
