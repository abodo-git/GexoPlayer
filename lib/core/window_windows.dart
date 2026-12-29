import 'dart:async';
import 'dart:math' as math;
import 'dart:io' show exit;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'app_log.dart';
import 'async_guard.dart';
import 'frame.dart';
import 'tray.dart';
import 'window_size.dart';

/// The app's own window, built on window_manager's 0.5.x singleton API.
///
/// Two jobs that are really one: the close button's decision (hide to the tray
/// rather than quit) and the frame the window wears. Both are here because
/// they are the same window and the same close, and because with no title bar
/// the app's own close button is the only close there is.
class WindowsWindow with WindowListener implements WindowPort, FramePort {
  final Future<void> Function() onCloseRequested;

  final ValueNotifier<bool> _max = ValueNotifier(false);

  bool _watching = false;
  bool _quitting = false;
  bool _resizable = true;

  /// Where the window size is kept, set by main. Null on a build with no window
  /// of its own, and null means the size is neither restored nor saved.
  GxWindowSizeStore? sizeStore;

  /// The last size written, so a resize that does not change it is not a write.
  Size? _sizeWritten;

  /// Tracked here rather than read back from the window: isVisible() is async
  /// and the tray menu is drawn from a synchronous getter, so a local flag is
  /// what keeps the label and the window in step.
  bool _visible = true;

  /// Down in the taskbar, tracked the same way and for the same reason as
  /// [_visible]: the answer is needed before the next await, and
  /// isMinimized() is a round trip.
  bool _minimized = false;

  WindowsWindow(this.onCloseRequested);

  /// Take the window over: intercept the close button, and follow the window's
  /// own maximised state. Called once, before the first frame.
  Future<void> watch() async {
    if (_watching) return;
    await windowManager.ensureInitialized();
    // With this set the close button asks instead of closing, and the answer
    // is [onWindowClose] below. It is also what makes Alt+F4 and the taskbar's
    // Close go through the same path as the app's own button: they are all
    // WM_CLOSE, and this is where WM_CLOSE stops.
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    _resizable = await windowManager.isResizable();
    _max.value = await windowManager.isMaximized();
    _watching = true;
    await _restoreSize();
  }

  /// Opens at the size the window was last left at.
  ///
  /// The size is clamped to this display before it is applied: a size saved on
  /// a bigger monitor would otherwise open a window whose right edge is off the
  /// screen, and the only way back is to know to resize it.
  Future<void> _restoreSize() async {
    final store = sizeStore;
    if (store == null) return;
    final saved = await store.read();
    if (saved == null) return;
    final sized = restoreWindowSize(
      width: saved.width,
      height: saved.height,
      display: await _workArea(),
    );
    if (sized == null) return;
    await windowManager.setSize(sized);
    _sizeWritten = sized;
  }

  /// A resize is the person saying how big they want it; it is saved as they
  /// go, so closing the app any way at all keeps it.
  @override
  void onWindowResize() {
    // write() is the log; it swallows its own failure.
    unawaited(_saveSize());
  }

  Future<void> _saveSize() async {
    final store = sizeStore;
    if (store == null) return;
    try {
      // A maximized window is the screen's size, not a choice; restoring it
      // would open maximized-shaped on a smaller screen.
      if (await windowManager.isMaximized()) return;
      final s = await windowManager.getSize();
      if (_sizeWritten == s) return;
      _sizeWritten = s;
      await store.write(s);
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('WINDOW size could not be read, not saved: $e'));
    }
  }

  // --- FramePort -----------------------------------------------------------

  @override
  ValueListenable<bool> get maximized => _max;

  @override
  bool get resizable => _resizable;

  @override
  Future<void> startDragging() => windowManager.startDragging();

  @override
  Future<void> setSize(Size size) async {
    // A maximised window ignores a size change, and a mode switch on a
    // maximised window should still land the shape he asked for.
    if (await windowManager.isMaximized()) await windowManager.unmaximize();
    await windowManager.setSize(await _heldToWorkArea(size));
  }

  /// The area a window may use: the display minus what the shell keeps for
  /// itself - the taskbar, on whichever edge it is docked, at whatever size.
  ///
  /// A window sized to the display instead put its own bottom row behind the
  /// taskbar: medium mode asks for 540x860, a 768-high screen took the 768, and
  /// the transport - the one row a listener is always reaching for - was the
  /// part that disappeared under it. `visibleSize` is the work area, and it
  /// follows a taskbar that moves, is resized, or is set to auto-hide (in which
  /// case it reports the whole monitor, which is right: nothing is being kept
  /// from the window). Null when the platform cannot say, and then nothing is
  /// clamped rather than guessed.
  Future<Size?> _workArea() async {
    try {
      final display = await screenRetriever.getPrimaryDisplay();
      return display.visibleSize ?? display.size;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write(
          'WINDOW work area unknown, sizes are not held to it: $e'));
      return null;
    }
  }

  /// [size], held inside the work area. A size the work area cannot hold is
  /// clamped to it, because a window taller than the space it is shown in puts
  /// its own controls where nobody can reach them.
  Future<Size> _heldToWorkArea(Size size) async {
    final work = await _workArea();
    if (work == null) return size;
    return Size(
      math.min(size.width, work.width),
      math.min(size.height, work.height),
    );
  }

  @override
  Future<void> setMinimumSize(Size floor) async {
    try {
      await windowManager.setMinimumSize(floor);
    } catch (e) {
      // A window manager that will not take a floor leaves a window that can
      // be dragged too small, which is where it already was.
      gxUnawaited(GxAppLog.write('FLOOR not taken: $e'), 'window floor');
    }
  }

  @override
  Future<void> setTitle(String title) => windowManager.setTitle(title);

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
    _max.value = await windowManager.isMaximized();
  }

  @override
  Future<void> close() => onCloseRequested();

  @override
  Future<GxFrameMode> applyMode(GxFrameMode mode) async {
    try {
      await windowManager.ensureInitialized();
      if (mode == GxFrameMode.custom) {
        // TitleBarStyle.hidden keeps the frame Windows resizes and snaps with,
        // and drops only the caption: that is the whole reason for this style
        // rather than setAsFrameless(), which takes the resize border with it.
        await windowManager.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: false,
        );
      } else {
        await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      }
      _max.value = await windowManager.isMaximized();
      return mode;
    } catch (e) {
      // A window with no caption and no working window manager is a window
      // with no way out, so a refusal falls back to the bar Windows draws.
      gxUnawaited(GxAppLog.write('FRAME fell back to the native title bar: $e'),
          'window frame fallback');
      try {
        await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      } catch (e) {
        // Both the custom frame and the way back to the native one failed. The
        // window may then have no caption at all, which is the one case here
        // that costs the person a way to close it - so it says what was lost.
        gxUnawaited(
            GxAppLog.write(
                'FRAME neither frame applied, window may have no caption: $e'),
            'window frame, neither applied');
      }
      return GxFrameMode.native;
    }
  }

  // --- Window events -------------------------------------------------------

  @override
  void onWindowClose() {
    // Written down because the close path has to be observable: a build where
    // this never fires exits without the app's own quit ever running, and
    // nothing else would say so.
    GxAppLog.writeSync(
      'CLOSE the window manager reported a close request'
      '${_quitting ? " (already quitting)" : ""}',
    );
    if (_quitting) return; // on the way out: let it close
    unawaited(onCloseRequested());
  }

  @override
  void onWindowMaximize() => _max.value = true;

  @override
  void onWindowUnmaximize() => _max.value = false;

  @override
  void onWindowMinimize() => _minimized = true;

  @override
  void onWindowRestore() {
    _minimized = false;
    _max.value = false;
  }

  // --- WindowPort ----------------------------------------------------------

  @override
  bool get visible => _visible;

  @override
  bool get minimized => _minimized;

  @override
  Future<void> hide() async {
    await windowManager.hide();
    _visible = false;
  }

  @override
  Future<void> show() async {
    await windowManager.show();
    await windowManager.focus();
    _visible = true;
  }

  /// Back up from the taskbar. show() is not enough: it makes a hidden window
  /// visible, and a minimised one stays minimised through it.
  @override
  Future<void> restore() async {
    await windowManager.restore();
    _minimized = false;
    _visible = true;
  }

  @override
  Future<void> focus() => windowManager.focus();

  @override
  Future<void> quit() async {
    _quitting = true;
    // The close button is prevented above, so the window has to be told it may
    // go this time rather than simply asked to close again.
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
    // The window is gone, and what is left is the process: mpv's shutdown behind
    // it, which is the audio device coming down. Measured on Windows, same tree,
    // same close: 1896 ms with the device and 661 ms with none at all, so a
    // second of the person's time goes to tearing down a device for a program
    // that is exiting. Everything that had to be written is written before this
    // point - the quit path saves the state and the trace first - so the exit is
    // immediate and the operating system reclaims the device.
    exit(0);
  }
}
