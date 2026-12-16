import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

const lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n';

void main() {
  setUpAll(loadTestFonts);
  final dir = Platform.environment['SHOTS_DIR'];

  testWidgets('shots: up next, English', (tester) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final cover = File('test/fixtures/cover.png').readAsBytesSync();
    final tick = ValueNotifier(0);
    final pos = ValueNotifier(const Duration(seconds: 12));
    final dur = ValueNotifier(const Duration(minutes: 3, seconds: 41));
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () => tick.value++,
      checkFiles: false,
    );
    engine.playlist.add([
      GxTrack('/demo/blue_hour.mp3', 'Blue Hour')
        ..artist = 'Gexo Quartet'
        ..duration = const Duration(minutes: 3, seconds: 41)
        ..cover = cover
        ..metaLoaded = true,
      for (final e in [
        ('amber.flac', 'Amber', 'Alpha Trio', 4, 12),
        ('night_drive.mp3', 'Night Drive', 'Neon Harbor', 5, 3),
        ('long_way.mp3', 'The Long Way Home', 'Gexo Quartet', 3, 58),
        ('paper_boats.mp3', 'Paper Boats', 'Mira Sole', 4, 27),
      ])
        GxTrack('/demo/${e.$1}', e.$2)
          ..artist = e.$3
          ..duration = Duration(minutes: e.$4, seconds: e.$5)
          ..metaLoaded = true,
    ]);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: NowPlayingPage(
            engine: engine,
            changes: tick,
            position: pos,
            duration: dur,
            palette: modernPalette,
            lyricsLoader: (_) async => GxLyrics.parse(lrc),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'np_upnext_closed_en.png'));

    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir, 'np_upnext_sheet_en.png'));
  }, skip: dir == null);
}
