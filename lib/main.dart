import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'core/audio_service_port.dart';
import 'core/launch_args.dart';
import 'core/media_session.dart';
import 'ui/player_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  MediaSessionPort? session;
  if (Platform.isAndroid || Platform.isWindows) {
    session = await AudioServicePort.init();
  }
  runApp(GexoPlayerApp(session: session, launchFiles: audioFromArgs(args)));
}

class GexoPlayerApp extends StatelessWidget {
  final MediaSessionPort? session;
  final List<String> launchFiles;
  const GexoPlayerApp({super.key, this.session, this.launchFiles = const []});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GexoPlayer',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
    home: PlayerPage(sessionPort: session, launchFiles: launchFiles),
  );
}
