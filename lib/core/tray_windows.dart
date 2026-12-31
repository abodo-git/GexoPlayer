import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter/services.dart';
import 'package:tray_manager/tray_manager.dart';

import 'app_log.dart';
import 'strings.dart';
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

  /// The menu's look, set from the palette the app is showing.
  GxTrayLook look = const GxTrayLook();

  @override
  void setLook(GxTrayLook look) => this.look = look;

  /// The menu the app draws itself, in the runner. The system menu stays set
  /// underneath it as the fallback: if the window cannot be shown - an older
  /// runner, a shell that will not give it a place - the plain menu appears
  /// instead of nothing at all.
  static const MethodChannel _menu =
      MethodChannel('gexo/tray_menu');
  bool _menuListening = false;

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
    // An .ico on Windows and a .png on Linux: the Windows shell loads the icon
    // with LoadImage, which does not read a PNG, and the Linux AppIndicator host
    // takes a PNG and has no use for an .ico.
    final icon = Platform.isWindows
        ? 'assets/tray_icon.ico'
        : 'assets/tray_icon.png';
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
    // tray_manager's Linux side has no tooltip: the method is not implemented
    // there and the call throws MissingPluginException, which on the first run
    // was the one thing that made the tray look broken. The AppIndicator host
    // shows the icon without one.
    if (Platform.isWindows) {
      await trayManager.setToolTip('GexoPlayer');
    }
  }

  @override
  Future<void> setMenu(List<GxTrayItem> items) async {
    _byId.clear();
    final menu = Menu(items: [for (final item in items) _line(item)]);
    // Kept as the fallback the system menu is, and as the thing that answers
    // if the drawn menu cannot be shown.
    await trayManager.setContextMenu(menu);
    _lines = items;
  }

  List<GxTrayItem> _lines = const [];

  /// One character from Segoe MDL2 Assets per action. A row without an icon is
  /// a row in a list; a row with one is a row a person reads at a glance.
  static String glyphFor(GxTrayAction action, {required bool playing}) {
    switch (action) {
      case GxTrayAction.playPause:
        return playing ? '\uE769' : '\uE768';
      case GxTrayAction.previous:
        return '\uE892';
      case GxTrayAction.next:
        return '\uE893';
      case GxTrayAction.showHide:
        return '\uE7F4';
      case GxTrayAction.quit:
        return '\uE7E8';
    }
  }

  /// Asks the runner for the drawn menu. False when it could not be shown, in
  /// which case the caller puts the system one up.
  Future<bool> _showDrawnMenu() async {
    if (!_menuListening) {
      _menu.setMethodCallHandler((call) async {
        if (call.method != 'selected') return null;
        final id = call.arguments;
        if (id is int) {
          final action = _byId[id];
          if (action != null) onAction(action);
        }
        return null;
      });
      _menuListening = true;
    }
    final playing = _lines.any((l) => l.action == GxTrayAction.playPause &&
        l.label == tr('Pause'));
    try {
      final shown = await _menu.invokeMethod<bool>('show', {
        'rows': [
          for (var i = 0; i < _lines.length; i++)
            {
              'id': i,
              'label': _lines[i].label,
              'glyph': glyphFor(_lines[i].action, playing: playing),
              // The divider sits above the last line, which is Quit: the one
              // row that ends the app is the one that must not be hit by
              // mistake on the way to Hide.
              'divider': i == _lines.length - 1 &&
                  _lines[i].action == GxTrayAction.quit,
            },
        ],
        'rtl': GxL10n.rtl,
        'background': look.background,
        'text': look.text,
        'hover': look.hover,
        'divider': look.divider,
        'quiet': look.quiet,
      });
      return shown ?? false;
    } catch (_) {
      // error carries nothing: an older runner has no such channel, and the
      // system menu it was given is still set, so the icon keeps working.
      return false;
    }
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
  void onTrayIconRightMouseDown() => unawaited(_openMenu());

  /// The menu, opened without a click: the same path the right click takes.
  @override
  Future<void> openMenu() => _openMenu();

  /// The drawn menu, or the system one when it cannot be shown.
  Future<void> _openMenu() async {
    final shown = await _showDrawnMenu();
    if (!shown) await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final action = _byId[menuItem.id];
    if (action != null) onAction(action);
  }

  /// Takes the drawn menu down if it is up. The icon going away with a menu
  /// still on screen is a window of ours left behind.
  Future<void> _hideDrawnMenu() async {
    try {
      await _menu.invokeMethod<void>('hide');
    } catch (_) {
      // An older runner has no such channel, and has no menu of ours either.
    }
  }

  @override
  Future<void> hide() async {
    await _hideDrawnMenu();
    await trayManager.destroy();
    _byId.clear();
  }

  @override
  Future<void> dispose() async {
    await _hideDrawnMenu();
    if (_listening) {
      trayManager.removeListener(this);
      _listening = false;
    }
    _byId.clear();
    await trayManager.destroy();
  }
}
