import 'dart:async';

import 'app_log.dart';
import 'audio_engine.dart';
import 'quit_timing.dart';
import 'strings.dart';

/// Whether this platform gets a tray icon.
///
/// Windows and Linux: both desktops have a tray, and both reach it through
/// tray_manager - an .ico through the shell on Windows, a .png through an
/// AppIndicator host on Linux. The phone has a notification and no tray, and
/// macOS gets its own once it is built. One function, so the answer is in one
/// place rather than scattered through platform checks.
bool traySupportedOn(String platform) =>
    platform == 'windows' || platform == 'linux' || platform == 'macos';

/// What the tray menu can ask the player to do.
enum GxTrayAction { playPause, previous, next, showHide, quit }

/// One line of the tray menu, and what it does.
class GxTrayItem {
  final GxTrayAction action;
  final String label;
  const GxTrayItem(this.action, this.label);

  @override
  bool operator ==(Object other) =>
      other is GxTrayItem && other.action == action && other.label == label;

  @override
  int get hashCode => Object.hash(action, label);

  @override
  String toString() => 'GxTrayItem($action, $label)';
}

/// The menu, built from what the player is doing right now.
///
/// Play/pause is first because it is the reason the icon exists: the window is
/// hidden, and the one thing anyone reaches for there is the transport. The
/// skips only appear when the queue has somewhere to go, so a menu never offers
/// a button that does nothing. Hide/show and quit are always there - a window
/// hidden to the tray has to have a way back, and an app whose only way out is
/// the task manager is not finished.
List<GxTrayItem> gxTrayMenu({
  required bool playing,
  required bool canPrevious,
  required bool canNext,
  required bool windowVisible,
}) => [
  GxTrayItem(GxTrayAction.playPause, tr(playing ? 'Pause' : 'Play')),
  if (canPrevious) GxTrayItem(GxTrayAction.previous, tr('Previous')),
  if (canNext) GxTrayItem(GxTrayAction.next, tr('Next')),
  GxTrayItem(
    GxTrayAction.showHide,
    tr(windowVisible ? 'Hide to tray' : 'Show window'),
  ),
  GxTrayItem(GxTrayAction.quit, tr('Quit')),
];

/// The colours the tray menu is drawn in.
///
/// Integers rather than a palette: this file is core and has no business
/// importing the widget layer. The page fills them from the palette it is
/// showing, so the menu matches the app in every theme.
class GxTrayLook {
  const GxTrayLook({
    this.background = 0xFF191022,
    this.text = 0xFFF2ECFA,
    this.hover = 0xFF3A2C5A,
    this.divider = 0xFF3A2C4D,
    this.quiet = 0xFFA89CC4,
  });

  final int background;
  final int text;
  final int hover;
  final int divider;

  /// The tone the menu's version line is drawn in: the palette's quiet text, so
  /// the app's name and version sit under the actions without reading as one.
  final int quiet;
}

/// The tray icon as the platform sees it. Implemented with tray_manager on
/// Windows and by [FakeTrayIcon] in tests.
abstract class TrayIconPort {
  Future<void> show();
  Future<void> setMenu(List<GxTrayItem> items);

  /// The colours the menu is drawn in, from the palette the app is showing.
  void setLook(GxTrayLook look);

  /// Opens the menu the way a right click on the icon does. A machine with no
  /// notification area cannot be right-clicked, and the menu is drawn by the
  /// app, so it can still be opened and photographed there.
  Future<void> openMenu() async {}
  Future<void> hide();
  Future<void> dispose();
}

/// The window as the platform sees it. Implemented with window_manager on
/// Windows and by [FakeWindowPort] in tests.
abstract class WindowPort {
  bool get visible;

  /// Whether the window is down in the taskbar rather than hidden to the tray.
  /// The two are different to Windows - a hidden window is not "iconic" - and
  /// a launch that treated them the same did nothing at all to the one a person
  /// actually leaves the app in.
  bool get minimized;
  Future<void> hide();
  Future<void> show();
  Future<void> restore();
  Future<void> focus();
  Future<void> quit();
}

/// What closing the window means, in one place.
///
/// Closing quits. The dash and the tray menu's show/hide line are what hide,
/// and the tray menu's Quit is the same quit as the X rather than a second kind
/// of exit. If that ever has to change - closing hiding instead - it changes
/// here and nowhere else.
///
/// The first paragraph used to say the opposite, left over from before the
/// close button was decided: it argued that hiding was the point of a tray
/// icon. Two answers in one comment is worse than none, because the one a
/// reader believes is whichever they read first.
enum GxCloseAction { hide, quit }

const GxCloseAction gxCloseAction = GxCloseAction.quit;

/// Binds the tray icon and the window to the player.
///
/// The rules live here, in plain Dart, because a tray icon cannot be seen from
/// a test: what can be checked is which menu a given state produces, what each
/// item does to the engine, and what the close button decides.
class GxTrayController {
  final TrayIconPort tray;
  final WindowPort window;

  AudioEngine? _engine;
  bool _started = false;

  GxTrayController({required this.tray, required this.window});

  /// The engine arrives after the page that owns it is built.
  void attach(AudioEngine engine) => _engine = engine;

  /// The app's colours, for the menu the icon opens. The page calls this when
  /// the palette changes - it is the only part of the app that knows one.
  void setLook(GxTrayLook look) => tray.setLook(look);

  /// Open the menu without a click on the icon.
  Future<void> openMenu() => tray.openMenu();

  /// Put the icon up and draw the first menu. Before this, [refresh] does
  /// nothing: an icon that is not there cannot carry a menu.
  Future<void> start() async {
    try {
      await tray.show();
      _started = true;
      await refresh();
      await GxAppLog.write('TRAY started');
    } catch (e) {
      // A tray icon that does not start is a machine without one; the window
      // stays as it is and the app keeps working. Said in the log, because a
      // verification run has to be able to tell "no tray here" from "the tray
      // button did nothing".
      await GxAppLog.write('TRAY start failed: $e');
    }
  }

  /// Redraw the menu from the player's state. Cheap to call on every change.
  Future<void> refresh() async {
    if (!_started) return;
    final e = _engine;
    final many = (e?.playlist.tracks.length ?? 0) > 1;
    await tray.setMenu(
      gxTrayMenu(
        playing: e?.playing ?? false,
        canPrevious: many,
        canNext: many,
        windowVisible: window.visible,
      ),
    );
  }

  /// Called before the app goes away: stop the music and save, so a quit from
  /// the tray or the X leaves nothing playing and nothing unsaved.
  Future<void> Function()? beforeQuit;

  Future<void> handle(GxTrayAction action) async {
    final e = _engine;
    switch (action) {
      case GxTrayAction.playPause:
        await e?.toggle();
      case GxTrayAction.previous:
        await e?.previous();
      case GxTrayAction.next:
        await e?.next();
      case GxTrayAction.showHide:
        if (window.visible) {
          await window.hide();
        } else {
          await window.show();
        }
      case GxTrayAction.quit:
        // No refresh after this one: the process is on its way out, and asking
        // a window that no longer exists to redraw a menu is how a quit turns
        // into an exception on the way out.
        await quit();
        return;
    }
    await refresh();
  }

  /// A click on the icon itself, which is the same choice as the menu's
  /// hide/show line.
  Future<void> iconClicked() => handle(GxTrayAction.showHide);

  /// Close the app. The X, Alt+F4, the taskbar's Close and the tray menu's
  /// Quit all arrive here.
  ///
  /// The icon comes down before the window goes: a tray icon whose process
  /// exits without removing it is the ghost next to the clock that outlives the
  /// app, and it is the classic failure of this feature.
  Future<GxQuitTrace> quit() async {
    // Timed in phases, and the line goes to the log: a slow exit has to name
    // the part that is slow, on the machine where it is slow.
    GxAppLog.writeSync('QUIT the quit path in the app started');
    final trace = GxQuitTrace();
    await trace.time('stop and save', () async {
      try {
        await beforeQuit?.call();
      } catch (_) {
        // Nothing on the way out may stop the exit itself.
      }
    });
    await trace.time('tray icon', tray.dispose);
    // Written before the window goes, not after it, and that is the whole
    // lesson of the first two attempts: the process exits inside the window's
    // own close, so anything written after that call is written by a process
    // that no longer exists. Two attempts produced no line at all for exactly
    // that reason.
    //
    // The window phase is therefore not in the line. It is the total from the
    // Windows job minus these two, and the job prints both.
    GxAppLog.writeSync('${trace.line} (window phase runs after this line)');
    await trace.time('window', window.quit);
    return trace;
  }

  /// Put the window back on screen and in front.
  ///
  /// This is what a second launch means: the person asked for the app, it is
  /// already running, so the running copy comes up rather than a second one
  /// opening. Three states, not one - hidden to the tray, down in the taskbar,
  /// or on screen but behind another window - and each needs a different call,
  /// which is why the window is asked rather than assumed.
  Future<void> reveal() async {
    if (!window.visible) {
      await window.show();
    }
    if (window.minimized) {
      await window.restore();
    }
    await window.focus();
    await refresh();
  }

  /// Hide to the tray: the toolbar's dash, and the tray menu's hide line.
  Future<void> hideToTray() async {
    try {
      await window.hide();
      await GxAppLog.write('TRAY hide done, visible=${window.visible}');
    } catch (e) {
      await GxAppLog.write('TRAY hide failed: $e');
    }
    await refresh();
  }

  /// The window's own close request, which is a quit.
  Future<void> closeRequested() async {
    if (gxCloseAction == GxCloseAction.quit) {
      await quit();
      return;
    }
    await hideToTray();
  }

  Future<void> dispose() async {
    _started = false;
    await tray.dispose();
  }
}

/// Test double: records the menus it was given.
class FakeTrayIcon implements TrayIconPort {
  final List<List<GxTrayItem>> menus = [];
  int shows = 0;
  int hides = 0;
  bool disposed = false;

  List<GxTrayItem> get lastMenu => menus.last;
  List<GxTrayAction> get lastActions => lastMenu.map((i) => i.action).toList();

  @override
  Future<void> show() async => shows++;

  @override
  Future<void> setMenu(List<GxTrayItem> items) async => menus.add(items);

  @override
  void setLook(GxTrayLook look) => this.look = look;

  /// The last look handed over, for the test that reads it.
  GxTrayLook? look;

  @override
  Future<void> hide() async => hides++;

  /// How many times the menu was opened without a click, for the test that
  /// checks the runner's own path into it.
  int menusOpened = 0;

  @override
  Future<void> openMenu() async => menusOpened++;

  @override
  Future<void> dispose() async => disposed = true;
}

/// Test double: a window that is shown or hidden on request.
class FakeWindowPort implements WindowPort {
  bool _visible = true;
  bool _minimized = false;
  int shows = 0;
  int hides = 0;
  int restores = 0;
  int focuses = 0;
  int quits = 0;

  @override
  bool get visible => _visible;

  @override
  bool get minimized => _minimized;

  /// Test setup: the window is down in the taskbar.
  set minimized(bool value) => _minimized = value;

  @override
  Future<void> hide() async {
    hides++;
    _visible = false;
  }

  @override
  Future<void> show() async {
    shows++;
    _visible = true;
  }

  @override
  Future<void> restore() async {
    restores++;
    _minimized = false;
    _visible = true;
  }

  @override
  Future<void> focus() async => focuses++;

  @override
  Future<void> quit() async => quits++;
}
