import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  testWidgets('shot: seek readout previewing the destination mid-drag', (
    tester,
  ) async {
    await loadTestFonts();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    final fake = FakeBackend();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: fake,
            persist: false,
            initialTracks: [
              GxTrack('/m/0.mp3', 'Blue Hour')
                ..artist = 'Gexo Quartet'
                ..duration = const Duration(minutes: 4, seconds: 12)
                ..metaLoaded = true,
              GxTrack('/m/1.mp3', 'Amber')
                ..duration = const Duration(minutes: 3, seconds: 20)
                ..metaLoaded = true,
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    fake.emitDuration(const Duration(minutes: 4, seconds: 12));
    fake.emitPosition(const Duration(seconds: 37));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final slider = find.byKey(const ValueKey('seek-slider'));
    final rect = tester.getRect(slider);
    Offset at(double f) => Offset(rect.left + rect.width * f, rect.center.dy);
    // Finger down at the engine's position, dragged to about two thirds, and
    // held there for the shot: the readout shows 2:48 while the audio is
    // still at 0:37.
    await savePng(tester, key, '/tmp/shots/seek_idle.png');
    final g = await tester.startGesture(at(0.15));
    await tester.pump();
    await g.moveTo(at(0.55));
    await tester.pump();
    await g.moveTo(at(0.68));
    await tester.pump();
    await savePng(tester, key, '/tmp/shots/seek_scrub.png');
    await g.up();
    await tester.pump();
  });
}
