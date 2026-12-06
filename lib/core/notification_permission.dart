import 'package:flutter/services.dart';

/// One permission: the one that lets the media notification be visible.
///
/// Android 13 and later hides a foreground service's notification until the
/// user allows it, and a player whose lock-screen controls never appear looks
/// broken rather than restricted. Nothing else is asked for, which is why this
/// is a channel to the app's own activity rather than a plugin with a manifest
/// full of permissions the player does not use.
abstract class NotificationPermissionPort {
  Future<bool> request();
}

class NotificationPermission implements NotificationPermissionPort {
  static const _channel = MethodChannel('gexo/notifications');

  @override
  Future<bool> request() async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      // Desktop and tests: there is no notification permission to ask for.
      return true;
    }
  }
}

class FakeNotificationPermission implements NotificationPermissionPort {
  FakeNotificationPermission({this.granted = true});
  bool granted;
  int calls = 0;

  @override
  Future<bool> request() async {
    calls++;
    return granted;
  }
}

/// Ask once, and say why when the answer is no.
///
/// The ask happens when playback starts, not at launch: a permission dialog in
/// front of an app that has not done anything yet is the one people decline.
class GxNotificationAsk {
  final NotificationPermissionPort port;
  GxNotificationAsk(this.port);

  bool _asked = false;
  bool get asked => _asked;

  /// True when the caller should show the explanation: the request went out and
  /// came back refused. A second call never asks again.
  Future<bool> maybeAsk() async {
    if (_asked) return false;
    _asked = true;
    return !(await port.request());
  }
}
