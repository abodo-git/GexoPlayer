import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

const lrc =
    '[ti:ساعة زرقاء]\n[00:00.00]أضواء الشوارع تهمس على الشاطئ\n[00:05.00]الأمواج تحفظ الوقت على الرصيف\n'
    '[00:10.00]أمسك لون المساء\n[00:15.00]قبل أن يغيب من هنا\n';

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  testWidgets('shots: up next, Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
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
      GxTrack('/demo/a.mp3', 'ساعة زرقاء')
        ..artist = 'رباعي جيكسو'
        ..duration = const Duration(minutes: 3, seconds: 41)
        ..cover = cover
        ..metaLoaded = true,
      for (final e in [
        ('b.flac', 'عنبر', 'ثلاثي ألفا', 4, 12),
        ('c.mp3', 'طريق الليل', 'ميناء النيون', 5, 3),
        ('d.mp3', 'الطريق الطويل إلى البيت', 'رباعي جيكسو', 3, 58),
        ('e.mp3', 'قوارب ورقية', 'ميرا سول', 4, 27),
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
    await savePng(tester, key, p.join(dir!, 'np_upnext_closed_ar.png'));

    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir, 'np_upnext_sheet_ar.png'));
  }, skip: dir == null);
}
