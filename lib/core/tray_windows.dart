import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';

import 'app_log.dart';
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
    // An .ico, not a .png, and that is the whole bug he found: tray_manager
    // resolves the path correctly - it joins the executable's directory with
    // data/flutter_assets - but its Windows side loads the file with
    // LoadImage(..., IMAGE_ICON, ..., LR_LOADFROMFILE), which does not read a
    // PNG. The load returned NULL, the shell drew an empty slot, and the plugin
    // still answered true, so nothing anywhere reported a failure.
    final icon = 'assets/tray_icon.ico';
    await trayManager.setIcon(icon);
    // The plugin cannot tell us the load failed, so the one thing that can be
    // checked is that the file it was pointed at is really there. A missing
    // icon file is otherwise an empty slot and a successful return.
    final resolved = p.join(
      p.dirname(Platform.resolvedExecutable),
      'data/flutter_assets',
      icon,
    );
    if (!File(resolved).existsSync()) {
      // write() is the log; it swallows its own failure.
      unawaited(
        GxAppLog.write('TRAY icon missing at $resolved: the shell will draw an '
            'empty slot and report nothing'),
      );
    }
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
