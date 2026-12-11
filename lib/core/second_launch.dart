import 'package:flutter/services.dart';

/// The call Windows makes into the copy of the app that is already running when
/// the person launches it a second time.
///
/// The second process starts, finds the window of the first, sends one message,
/// and exits - so there is never a second player. The first copy takes the
/// message and puts itself on screen, which is the whole of what the person
/// asked for: they asked for the app, so the app comes up.
///
/// [channelName] and [method] are the same two strings the runner writes in
/// `windows/runner/flutter_window.cpp`. A channel whose ends disagree fails
/// silently, and silence is the bug this exists to fix, so a test reads the
/// runner's own source and fails if the two have drifted apart.
class GxSecondLaunch {
  static const channelName = 'gexo/activate';
  static const method = 'activate';

  static const _channel = MethodChannel(channelName);

  /// Take the signal, and call [onActivate] when it arrives.
  static void listen(Future<void> Function() onActivate) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == method) await onActivate();
      return null;
    });
  }
}
