import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'core/app_log.dart';
import 'core/audio_focus.dart';
import 'core/audio_service_port.dart';
import 'core/audio_session_focus.dart';
import 'core/launch_args.dart';
import 'core/media_session.dart';
import 'ui/player_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // One line per launch, so the log exists before anything goes wrong and a
  // report can say which build and which platform it came from.
  unawaited(
    GxAppLog.write(
      'start ${Platform.operatingSystem} ${Platform.version} args=$args',
    ),
  );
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
  runApp(
    GexoPlayerApp(
      session: session,
      focus: focus,
      launchFiles: audioFromArgs(args),
    ),
  );
}

class GexoPlayerApp extends StatelessWidget {
  final MediaSessionPort? session;
  final AudioFocusSource? focus;
  final List<String> launchFiles;
  const GexoPlayerApp({
    super.key,
    this.session,
    this.focus,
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
      launchFiles: launchFiles,
    ),
  );
}
