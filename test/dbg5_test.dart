import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'support.dart';

void main() {
  testWidgets('dbg5', (tester) async {
    await loadTestFonts();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final fake = FakeBackend();
    await tester.pumpWidget(MaterialApp(home: PlayerPage(backend: fake, persist: false, initialTracks: [GxTrack('/m/0.mp3','One')..metaLoaded = true])));
    await tester.pump();
    fake.emitDuration(const Duration(minutes: 4, seconds: 12));
    fake.emitPosition(const Duration(seconds: 37));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final seek = find.byKey(const ValueKey('seek-slider'));
    debugPrint('seek rect=${tester.getRect(seek)}');
    for (final e in find.byType(Slider).evaluate()) {
      debugPrint('slider rect=${tester.getRect(find.byWidget(e.widget))} themeActive=${SliderTheme.of(e).activeTrackColor}');
    }
  });
}
