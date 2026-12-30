import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/app_log.dart';
import 'core/backend.dart';
import 'core/audio_focus.dart';
import 'core/audio_service_port.dart';
import 'core/audio_session_focus.dart';
import 'core/crash_log.dart';
import 'core/frame.dart';
import 'core/launch_args.dart';
import 'core/launch_line.dart';
import 'core/second_launch.dart';
import 'core/silent_backend.dart';
import 'core/media_session.dart';
import 'core/state_store.dart';
import 'core/tray.dart';
import 'core/tray_windows.dart';
import 'core/window_size.dart';
import 'core/window_windows.dart';
import 'ui/player_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before anything else can throw: an error that escapes with no handler on it
  // leaves nothing in the log, and the log is the only place a person can point
  // at on a build with no console.
  installCrashLog();
  // One line per launch, so the log exists before anything goes wrong and a
  // report can say which platform it came from and where the log is.
  //
  // The path is resolved first: target() creates the folder, and the line that
  // names it has to be in the file that folder holds. write() is the log; it
  // swallows its own failure, and so does this - a run that cannot say where
  // its log is still runs.
  String logPath;
  try {
    logPath = (await GxAppLog.target()).path;
  } catch (_) {
    logPath = 'unknown';
  }
  // write() is the log; it swallows its own failure.
  unawaited(
    GxAppLog.write(
      gxLaunchLine(
        os: Platform.operatingSystem,
        osVersion: Platform.version,
        args: args,
        logPath: logPath,
      ),
    ),
  );
  // --no-audio runs with no audio device at all, which is how the close time is
  // separated from the audio subsystem: nothing else about the launch changes.
  final noAudio = noAudioFlag(args);
  if (!noAudio) MediaKit.ensureInitialized();
  MediaSessionPort? session;
  // The session is the notification, the lock screen and the media keys. Each
  // desktop answers with its own platform interface: audio_service_win on
  // Windows, MPRIS on Linux.
  if (Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS) {
    session = await AudioServicePort.init();
  }
  // A phone interrupts: a call, the headphones coming out. Windows has no such
  // events, and a player that stopped for a phantom one would be worse than one
  // that ignores them.
  AudioFocusSource? focus;
  if (Platform.isAndroid || Platform.isIOS) {
    focus = await AudioSessionFocus.start();
  }
  // The tray icon and the frame: one window, and one close. Windows only - the
  // phone has a notification instead of a tray, and the Linux build has
  // neither the tray host nor the GTK headers here.
  GxTrayController? tray;
  FramePort? frame;
  GxFrameMode frameMode = GxFrameMode.native;
  if (frameSupportedOn(Platform.operatingSystem)) {
    final window = WindowsWindow(() async => tray?.closeRequested())
      ..sizeStore = await GxWindowSizeStore.appDefault();
    // Nothing to report: a tray click the controller did not take leaves
    // the window and the menu as they were.
    final icon = WindowsTrayIcon((a) => unawaited(tray?.handle(a)));
    tray = GxTrayController(tray: icon, window: window);
    // The frame goes on before the first frame is drawn: a window that opens
    // with a title bar and then loses it is worse than either frame.
    frameMode = await window.applyMode(
      frameModeFor(
        nativeRequested:
            nativeTitleBarFlag(args) || await StateStore.savedNativeTitleBar(),
        supported: true,
      ),
    );
    frame = window;
    // Intercepted before anything is drawn. Alt+F4 and the taskbar's Close are
    // WM_CLOSE too, so they arrive at the same listener as the app's own
    // button and make the same decision.
    await window.watch();
    // Straight into the tray when asked. The runner does not show the window at
    // all on this flag, so there is nothing to hide and no flash of a window
    // that was only going to disappear; this call is what makes the app's own
    // state agree - visible false, and the tray line offering Show window.
    if (startHiddenFlag(args) || await StateStore.savedStartInTray()) {
      await tray.hideToTray();
    }
    // The tray menu, opened by its own code path after a delay. A machine with
    // no notification area has no icon to right-click, and the menu is drawn by
    // the app: GX_TRAY_MENU_DELAY=<ms> is how a verification run photographs it
    // instead of pretending a right click happened.
    final trayMenuWatch = Platform.environment['GX_TRAY_MENU_WATCH'];
    if (trayMenuWatch != null && trayMenuWatch.isNotEmpty) {
      Timer.periodic(const Duration(milliseconds: 200), (timer) async {
        if (!File(trayMenuWatch).existsSync()) return;
        timer.cancel();
        try {
          File(trayMenuWatch).deleteSync();
        } catch (_) {
          // The file is a signal, not a resource: a delete that fails only
          // means the next poll opens the menu again.
        }
        await tray?.openMenu();
      });
    }
    // A second launch: Windows finds this window and tells it, and this copy
    // comes back on screen instead of a second player opening. Registered next
    // to the window it acts on, so "the app is already running" is answered in
    // one place. On a platform that never sends it, listening costs nothing.
    GxSecondLaunch.listen(() async {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write(
        'SECOND LAUNCH: the running window was brought to the front '
        'instead of opening a second player',
      ));
      await tray?.reveal();
    });
  }
  runApp(
    GexoPlayerApp(
      backend: noAudio ? GxSilentBackend() : null,
      session: session,
      focus: focus,
      tray: tray,
      frame: frame,
      frameMode: frameMode,
      launchFiles: audioFromArgs(args),
    ),
  );
}

class GexoPlayerApp extends StatelessWidget {
  /// Null means the real audio backend; [GxSilentBackend] means the launch
  /// asked for no device.
  final AudioBackend? backend;
  final MediaSessionPort? session;
  final AudioFocusSource? focus;
  final GxTrayController? tray;
  final FramePort? frame;
  final GxFrameMode frameMode;
  final List<String> launchFiles;
  const GexoPlayerApp({
    super.key,
    this.backend,
    this.session,
    this.focus,
    this.tray,
    this.frame,
    this.frameMode = GxFrameMode.native,
    this.launchFiles = const [],
  });
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GexoPlayer',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
    home: PlayerPage(
      backend: backend,
      sessionPort: session,
      audioFocus: focus,
      tray: tray,
      frame: frame,
      frameMode: frameMode,
      launchFiles: launchFiles,
    ),
  );
}
