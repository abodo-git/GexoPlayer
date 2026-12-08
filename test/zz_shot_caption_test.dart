// ignore_for_file: deprecated_member_use

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  testWidgets('shot: the app\'s own title bar over the player', (tester) async {
    await loadTestFonts();
    tester.view.physicalSize = const Size(1000, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: FakeFramePort(),
            frameMode: GxFrameMode.custom,
            initialTracks: [
              for (var i = 0; i < 3; i++)
                GxTrack('/m/$i.mp3', 'Track ${i + 1}')
                  ..artist = 'Gexo Quartet'
                  ..duration = const Duration(minutes: 3, seconds: 20)
                  ..metaLoaded = true,
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await savePng(tester, key, '/tmp/shots/caption_desktop.png');
  });

  testWidgets('shot: the same toolbar at 360', (tester) async {
    await loadTestFonts();
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: FakeFramePort(),
            frameMode: GxFrameMode.custom,
            initialTracks: [
              GxTrack('/m/0.mp3', 'Track 1')
                ..artist = 'Gexo Quartet'
                ..duration = const Duration(minutes: 3, seconds: 20)
                ..metaLoaded = true,
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await savePng(tester, key, '/tmp/shots/caption_360.png');
  });
}
