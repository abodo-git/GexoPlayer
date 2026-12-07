import 'dart:async';

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'tray.dart';

/// The Windows tray icon, built on tray_manager's 0.5.x singleton API.
///
/// The newer 0.9.x line compiles a native core through Dart build hooks at
/// test time, and that needs GTK3, X11 and Xi development headers on the
/// machine running the tests. Pinning the 0.5.x line keeps `flutter test`
/// runnable everywhere with no extra system packages and no CI change; the
/// cost is that an eventual upgrade to 0.9.x is a rewrite of this file, not a
/// version bump.
class WindowsTrayIcon with TrayListener implements TrayIconPort {
  final void Function(GxTrayAction) onAction;

  /// Which menu line was clicked, keyed by the id tray_manager assigned it.
  /// The menu is rebuilt on every state change, so ids are re-mapped with it
  /// rather than assumed to be stable across redraws.
  final Map<int, GxTrayAction> _byId = {};
  bool _listening = false;

  WindowsTrayIcon(this.onAction);

  @override
  Future<void> show() async {
    if (!_listening) {
      trayManager.addListener(this);
      _listening = true;
    }
    // tray_manager resolves this against data/flutter_assets next to the
    // executable, so the asset key is all it needs in debug and in release.
    await trayManager.setIcon('assets/tray_icon.png');
    await trayManager.setToolTip('GexoPlayer');
  }

  @override
  Future<void> setMenu(List<GxTrayItem> items) async {
    _byId.clear();
    final menu = Menu(items: [for (final item in items) _line(item)]);
    await trayManager.setContextMenu(menu);
  }

  MenuItem _line(GxTrayItem item) {
    final line = MenuItem(key: item.action.name, label: item.label);
    _byId[line.id] = item.action;
    return line;
  }

  /// A left click on the icon is the menu's hide/show line: the window comes
  /// back if it is gone, and gets out of the way if it is there.
  @override
  void onTrayIconMouseDown() => onAction(GxTrayAction.showHide);

  /// A right click is how the menu is reached. Windows only opens a context
  /// menu on right click when asked; without this the menu would be attached
  /// but never appear.
  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final action = _byId[menuItem.id];
    if (action != null) onAction(action);
  }

  @override
  Future<void> hide() async {
    await trayManager.destroy();
    _byId.clear();
  }

  @override
  Future<void> dispose() async {
    if (_listening) {
      trayManager.removeListener(this);
      _listening = false;
    }
    _byId.clear();
    await trayManager.destroy();
  }
}

/// The app's own window, built on window_manager's 0.5.x singleton API.
///
/// Closing the window is intercepted here rather than left to the platform:
/// with the tray on, the close button hides, and only the tray menu's Quit or
/// the same request with [quitting] set lets the window go.
class WindowsWindow with WindowListener implements WindowPort {
  final Future<void> Function() onCloseRequested;

  bool _watching = false;
  bool _quitting = false;

  /// Tracked here rather than read back from the window: isVisible() is async
  /// and the menu is drawn from a synchronous getter, so a local flag is what
  /// keeps the label and the window in step.
  bool _visible = true;

  WindowsWindow(this.onCloseRequested);

  /// Intercept the close button. Called once, after the first frame.
  Future<void> watch() async {
    if (_watching) return;
    await windowManager.ensureInitialized();
    // With this set the close button asks instead of closing, and the answer
    // is [onWindowClose] below.
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    _watching = true;
  }

  @override
  void onWindowClose() {
    if (_quitting) return; // on the way out: let it close
    unawaited(onCloseRequested());
  }

  @override
  bool get visible => _visible;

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

  @override
  Future<void> quit() async {
    _quitting = true;
    // The close button is prevented above, so the window has to be told it may
    // go this time rather than simply asked to close again.
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }
}
