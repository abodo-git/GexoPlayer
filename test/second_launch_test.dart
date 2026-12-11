import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/second_launch.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/tray.dart';

/// A second launch, from the message to the window.
///
/// What he reported: he opens the app while it is already running and hidden in
/// the tray, and nothing happens at all, as if the program were not responding.
/// The second process found the first and exited - and then called
/// SetForegroundWindow on a window that was hidden rather than minimised, which
/// does nothing anyone can see.
///
/// Two halves, and only one of them can be run here. The Windows half posts a
/// message at a window and cannot be executed on this machine at all; the Dart
/// half is what the message lands on, and that is what this file pins: the two
/// ends agree on the name they talk over, and an arriving message puts the
/// window back on screen whether it was hidden to the tray, down in the taskbar,
/// or on screen behind something else.

const _codec = StandardMethodCodec();

/// Deliver a platform call the way the runner's InvokeMethod does.
Future<void> _fromWindows(String method) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    GxSecondLaunch.channelName,
    _codec.encodeMethodCall(MethodCall(method)),
    (_) {},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the runner and the app talk over the same name', () {
    // A channel whose two ends disagree does nothing and says nothing, which is
    // the exact shape of the bug being fixed. The strings are written twice, in
    // two languages, so this reads the runner's own source rather than trusting
    // that they still match.
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final main = File('windows/runner/main.cpp').readAsStringSync();
    final header = File('windows/runner/flutter_window.h').readAsStringSync();

    expect(runner, contains('"${GxSecondLaunch.channelName}"'),
        reason: 'the runner does not open a channel named '
            '${GxSecondLaunch.channelName}');
    expect(runner, contains('"${GxSecondLaunch.method}"'),
        reason: 'the runner does not invoke ${GxSecondLaunch.method}');
    // The message the second launch posts is the one the window handles, and
    // both take it from the same constant rather than each writing a number.
    expect(main, contains('kGexoActivateMessage'),
        reason: 'the second launch does not post the activation message');
    expect(runner, contains('kGexoActivateMessage'),
        reason: 'the window does not handle the activation message');
    expect(header, contains('kGexoActivateMessage ='));
    // A hidden window is not iconic, which is what the old branch got wrong, so
    // the launch that finds one has to make it visible and not only foreground.
    expect(main, contains('IsWindowVisible'),
        reason: 'a hidden window would be left invisible');
    expect(main, contains('PostMessageW'));
  });

  test('a hidden window is shown, focused, and the menu says so', () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    expect(window.visible, isFalse);
    expect(tray.lastActions.last, GxTrayAction.quit,
        reason: 'the menu should be offering Show window, not Hide to tray');

    GxL10n.lang = GxLang.en;
    await c.reveal();

    expect(window.shows, 1, reason: 'the window was not shown');
    expect(window.focuses, 1, reason: 'the window was not brought to the front');
    expect(window.visible, isTrue);
    // The tray line follows the window: it now offers to hide again rather than
    // to show a window that is already there.
    final line = tray.lastMenu
        .firstWhere((i) => i.action == GxTrayAction.showHide);
    expect(line.label, tr('Hide to tray'));
  });

  test('a window down in the taskbar is restored, not just shown', () async {
    // show() makes a hidden window visible and leaves a minimised one
    // minimised, so the two states need two different calls. This is the case
    // the old code half-handled and the one a person hits after clicking the
    // taskbar button instead of the tray icon.
    final tray = FakeTrayIcon();
    final window = FakeWindowPort()..minimized = true;
    final c = GxTrayController(tray: tray, window: window);
    await c.start();

    await c.reveal();

    expect(window.restores, 1, reason: 'the minimised window was not restored');
    expect(window.shows, 0,
        reason: 'showing a minimised window leaves it minimised');
    expect(window.minimized, isFalse);
    expect(window.focuses, 1);
  });

  test('a window already on screen is brought forward and nothing else',
      () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();

    await c.reveal();

    expect(window.shows, 0);
    expect(window.restores, 0);
    expect(window.focuses, 1, reason: 'it was left behind another window');
  });

  test('the message from Windows reaches the window', () async {
    // End to end through the channel: the call the runner sends, delivered as
    // the platform delivers it, with the real handler registered by
    // GxSecondLaunch.listen.
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    GxSecondLaunch.listen(() => c.reveal());

    await _fromWindows(GxSecondLaunch.method);
    await Future<void>.delayed(Duration.zero);

    expect(window.shows, 1,
        reason: 'the second launch reached the channel and nothing moved');
    expect(window.visible, isTrue);
  });

  test('another method on the channel is not a launch', () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    GxSecondLaunch.listen(() => c.reveal());

    await _fromWindows('somethingElse');
    await Future<void>.delayed(Duration.zero);

    expect(window.shows, 0);
    expect(window.visible, isFalse);
  });
}
