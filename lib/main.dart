import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'core/audio_focus.dart';
import 'core/audio_service_port.dart';
import 'core/audio_session_focus.dart';
import 'core/launch_args.dart';
import 'core/media_session.dart';
import 'core/tray.dart';
import 'core/tray_windows.dart';
import 'ui/player_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  MediaSessionPort? session;
  if (Platform.isAndroid || Platform.isWindows) {
    session = await AudioServicePort.init();
  }
  // A phone interrupts: a call, the headphones coming out. Windows has no such
  // events, and a player that stopped for a phantom one would be worse than one
  // that ignores them.
  AudioFocusSource? focus;
  if (Platform.isAndroid || Platform.isIOS) {
    focus = await AudioSessionFocus.start();
  }
  // The tray icon: the window can be hidden to it, and the menu is the only
  // way back. Windows only - the phone has a notification instead, and the
  // Linux build has neither the tray host nor the GTK headers here.
  GxTrayController? tray;
  if (traySupportedOn(Platform.operatingSystem)) {
    final icon = WindowsTrayIcon((a) => unawaited(tray?.handle(a)));
    final window = WindowsWindow(() async => tray?.closeRequested());
    tray = GxTrayController(tray: icon, window: window);
    // The close button is intercepted once the window exists, which is after
    // the first frame rather than before runApp.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(window.watch()));
  }
  runApp(
    GexoPlayerApp(
      session: session,
      focus: focus,
      tray: tray,
      launchFiles: audioFromArgs(args),
    ),
  );
}

class GexoPlayerApp extends StatelessWidget {
  final MediaSessionPort? session;
  final AudioFocusSource? focus;
  final GxTrayController? tray;
  final List<String> launchFiles;
  const GexoPlayerApp({
    super.key,
    this.session,
    this.focus,
    this.tray,
    this.launchFiles = const [],
  });
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GexoPlayer',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
    home: PlayerPage(
      sessionPort: session,
      audioFocus: focus,
      tray: tray,
      launchFiles: launchFiles,
    ),
  );
}
