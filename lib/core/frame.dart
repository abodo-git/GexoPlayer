import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

import 'strings.dart';

/// Which title bar the window has: the one Windows draws, or the app's own.
enum GxFrameMode { native, custom }

/// Whether this platform can host the app's own title bar.
///
/// Windows only, for the same reason the tray is: the caption is drawn to
/// Windows' own conventions - buttons at the top right, a 32px strip, drag to
/// snap - and the phone has no window to draw it on.
// The frame is drawn by the app on the two desktops that have a window the
// app can own: Windows through the runner's own window, Linux through GTK
// and window_manager. The phone has no frame to draw.
bool frameSupportedOn(String platform) =>
    platform == 'windows' || platform == 'linux' || platform == 'macos';

/// The launch flag that puts the system title bar back for one run.
///
/// The custom frame is the one change here that can leave the app hard to use:
/// if the caption is drawn somewhere unreachable, or the window will not drag,
/// there has to be a way in that does not depend on the app's own controls. It
/// changes nothing that is saved, so the next normal launch is unchanged.
const String gxNativeTitleBarFlag = '--native-title-bar';

bool nativeTitleBarFlag(List<String> args) => args.contains(gxNativeTitleBarFlag);

/// The frame to use, from what was asked for and what the platform can do.
///
/// A platform that cannot draw a caption keeps the native bar rather than
/// getting a window with no way to move it.
GxFrameMode frameModeFor({
  required bool nativeRequested,
  required bool supported,
}) => (!supported || nativeRequested) ? GxFrameMode.native : GxFrameMode.custom;

/// The window's buttons, in the toolbar, in the order they read.
///
/// Minimise and minimise-to-tray are two answers, not one: the dash puts the
/// window down in the taskbar, where a click brings it back, and the tray
/// button takes it off the taskbar altogether and leaves the tray icon as the
/// way in. They used to be one button doing the second, which is the button he
/// asked to split. Maximise is the caption's own square, between the tray
/// button and the close, and it toggles to restore the way every other window's
/// does.
enum GxWindowButton { minimize, minimizeToTray, maximize, close }

/// What a button is called, in the person's language. This is also the label a
/// screen reader reads, so each button has its own.
///
/// [maximized] is the window's state, not the last thing the button did: the
/// square toggles, so while the window is maximised the same button says
/// Restore and draws the restore glyph. The window can be maximised by a double
/// click or by a snap as well, so the label follows the window.
String windowButtonTooltip(GxWindowButton button, {bool maximized = false}) =>
    switch (button) {
      GxWindowButton.minimize => tr('Minimise'),
      GxWindowButton.minimizeToTray => tr('Minimise to tray'),
      GxWindowButton.maximize => maximized ? tr('Restore') : tr('Maximise'),
      GxWindowButton.close => tr('Close'),
    };

/// The window as the app's own frame needs it.
///
/// Implemented with window_manager on Windows and by [FakeFramePort] in tests.
/// Nothing here decides anything: the rules about which buttons exist and what
/// they are called live above, so they can be checked without a window.
abstract class FramePort {
  /// Maximised, as a listenable rather than a value.
  ///
  /// The window can be maximised by a double click, by dragging it to the top
  /// of the screen, or by the system - not only by this button - so the button
  /// follows the window instead of its own last tap.
  ValueListenable<bool> get maximized;

  /// Whether the window can be resized, which decides whether a maximise
  /// button is offered at all.
  bool get resizable;

  /// Hand the drag to Windows, so the move is the native one: snap to the
  /// screen edges and the drag-off-the-top restore come with it, and no
  /// hand-rolled move can match them.
  Future<void> startDragging();

  /// Set the window's size, which is what makes a mode switch a window change
  /// and not only a different arrangement of the same rectangle.
  Future<void> setSize(Size size);

  /// The smallest the window may be dragged. Each mode has its own floor, and
  /// a floor nothing applies is a promise the window manager never hears.
  Future<void> setMinimumSize(Size floor);

  Future<void> minimize();
  Future<void> toggleMaximize();

  /// Close, by the same decision the window's own close button makes. The
  /// caption does not get its own opinion about what closing means.
  Future<void> close();

  /// Put a frame on the window, and report the one actually in force: a window
  /// manager that refuses leaves the native bar rather than a window with no
  /// way out.
  Future<GxFrameMode> applyMode(GxFrameMode mode);

  /// The window's own caption and its taskbar entry.
  ///
  /// A player that shows one thing all day says the app's name in the taskbar
  /// whatever is playing, which is the one place the person looks when the
  /// window is behind something else.
  Future<void> setTitle(String title);
}

/// The caption for what is playing, or the app's name when nothing is.
///
/// Kept out of the window code so the wording can be checked without a window:
/// "Artist - Title" is what every other player writes, and a track with no
/// artist does not get a leading dash.
String gxWindowTitle({String? title, String? artist, required String app}) {
  final t = title?.trim() ?? '';
  final a = artist?.trim() ?? '';
  if (t.isEmpty) return app;
  return a.isEmpty ? '$t \u00b7 $app' : '$a \u00b7 $t \u00b7 $app';
}

/// Test double: records what the caption asked for.
class FakeFramePort implements FramePort {
  final ValueNotifier<bool> _max = ValueNotifier(false);
  final List<String> calls = [];

  GxFrameMode mode = GxFrameMode.custom;

  @override
  bool resizable = true;

  @override
  ValueListenable<bool> get maximized => _max;

  @override
  Future<void> startDragging() async => calls.add('drag');

  @override
  Future<void> setSize(Size size) async =>
      calls.add('size:${size.width.round()}x${size.height.round()}');

  @override
  Future<void> setMinimumSize(Size floor) async =>
      calls.add('floor:${floor.width.round()}x${floor.height.round()}');

  @override
  Future<void> minimize() async => calls.add('minimize');

  @override
  Future<void> toggleMaximize() async {
    calls.add('toggleMaximize');
    _max.value = !_max.value;
  }

  @override
  Future<void> close() async => calls.add('close');

  @override
  Future<void> setTitle(String title) async => calls.add('title:$title');

  @override
  Future<GxFrameMode> applyMode(GxFrameMode m) async {
    calls.add('mode:${m.name}');
    mode = m;
    return m;
  }
}
