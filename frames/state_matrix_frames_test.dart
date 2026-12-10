import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// Every state the now-playing screen and the up-next sheet can be in, drawn.
///
/// Every defect that mattered this week lived in a state the default frame never
/// reaches: a resting meter against a loud one, an empty queue against a full
/// one, a no-track title against a track title. So the states are enumerated
/// here rather than picked by hand, one frame per cell, and the cells that
/// cannot be produced are listed in the log as findings - a state the app
/// cannot render is either unreachable or unbuilt.
const _lrc =
    '[ti:Blue Hour]\n[00:00.00]Streetlights hum along the shore\n[00:05.00]Waves keep time on the empty pier\n'
    '[00:10.00]Hold the colour of the evening\n[00:15.00]Before it fades from here\n';

const _longArabic = 'أغنية الصباح الباكر على الطريق السريع قبل أن يزول اللون';

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  /// One cell of the matrix: a name, a language, and how to build the state.
  Future<void> cell(
    WidgetTester tester,
    String name, {
    GxLang lang = GxLang.ar,
    bool withTrack = true,
    bool cover_ = true,
    bool lyrics = true,
    String? title,
    bool untagged = false,
    Duration duration = const Duration(minutes: 3, seconds: 41),
    int queue = 3,
    bool playing = true,
    String? levelDb,
    bool errorOnFirst = false,
    bool sheet = false,
    bool missingAfter = false,
  }) async {
    GxL10n.lang = lang;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final fake = FakeBackend();
    if (levelDb != null) {
      fake.properties[AudioEngine.levelProperty()] = levelDb;
    }
    final engine = AudioEngine(
      backend: fake,
      onChanged: () {},
      checkFiles: false,
    );
    if (withTrack) {
      final tracks = demoTracks(cover: cover_ ? cover : null);
      if (untagged) {
        tracks[0] = GxTrack.fromPath('/demo/blue_hour_final_v2.mp3');
      }
      if (title != null) {
        tracks[0].title = title;
        tracks[0].artist = 'جيكسو كوارتيت';
        tracks[0].album = 'ألبوم تجريبي طويل الاسم';
      }
      tracks[0].duration = duration;
      final list = tracks.take(queue).toList();
      if (playing) {
        await engine.addTracks(list);
      } else {
        engine.playlist.add(list);
        // Paused: the queue is loaded but nothing is playing, which is the
        // state a meter has to survive without looking broken. stop() rather
        // than playOrPause(), which on a fresh fake turns playing ON.
        await fake.stop();
      }
      if (missingAfter) {
        // A track that is still in the queue but whose file is gone: the row
        // is the state, so it has to be drawn, not only asserted in a test.
        engine.playlist.tracks[1].missing = true;
      }
      if (errorOnFirst) {
        // A file that is not there: the engine marks it missing and skips.
        engine.playlist.tracks.insert(
          0,
          GxTrack('/demo/gone.mp3', 'Gone')..duration = duration,
        );
        await engine.playIndex(0);
        fake.emitError('Failed to open /demo/gone.mp3');
        // The skip is a chain of awaits (error -> skip -> play next); one pump
        // can land before lastSkipped is set and the cell would then be a
        // frame of a state the screen never reached.
        await tester.pumpAndSettle();
      }
    }
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: NowPlayingPage(
            engine: engine,
            changes: ValueNotifier(0),
            // With no track there is no position and no length: a frame that
            // hands the screen a duration it could not have is a frame of a
            // state the app cannot be in.
            position: ValueNotifier(
              withTrack ? const Duration(seconds: 65) : Duration.zero,
            ),
            duration: ValueNotifier(withTrack ? duration : Duration.zero),
            palette: modernPalette,
            lyricsLoader: (_) async => lyrics ? GxLyrics.parse(_lrc) : null,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 320)),
    );
    await tester.pumpAndSettle();
    if (sheet) {
      await tester.tap(find.byKey(const ValueKey('np-up-next')));
      await tester.pumpAndSettle();
    }
    debugPrint(
      'MATRIX cell=$name lang=${lang.name} '
      'exception=${tester.takeException()}',
    );
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/matrix/${name}_${lang.name}.png');
    }
  }

  // The screen, one frame per state. Arabic throughout, because that is what he
  // reads, with English on the two that are about text rather than layout.
  testWidgets('MATRIX track, cover, lyrics, queue', (t) => cell(t, 'track_full', levelDb: '-1'));
  testWidgets('MATRIX nothing playing', (t) => cell(t, 'nothing_playing', withTrack: false));
  testWidgets('MATRIX no cover', (t) => cell(t, 'no_cover', cover_: false));
  testWidgets('MATRIX untagged name', (t) => cell(t, 'untagged', untagged: true, lyrics: false));
  testWidgets('MATRIX long Arabic title', (t) => cell(t, 'long_title', title: _longArabic));
  testWidgets('MATRIX no lyrics', (t) => cell(t, 'no_lyrics', lyrics: false));
  testWidgets('MATRIX unknown duration', (t) => cell(t, 'unknown_duration', duration: Duration.zero));
  testWidgets('MATRIX one track, nothing after it', (t) => cell(t, 'single_track', queue: 1));
  testWidgets('MATRIX forty tracks', (t) => cell(t, 'many_tracks', queue: 40));
  testWidgets('MATRIX paused', (t) => cell(t, 'paused', playing: false));
  testWidgets('MATRIX unreadable file skips', (t) => cell(t, 'error_skip', errorOnFirst: true));
  testWidgets('MATRIX full, English', (t) => cell(t, 'track_full', lang: GxLang.en, levelDb: '-1'));
  testWidgets('MATRIX nothing playing, English', (t) => cell(t, 'nothing_playing', lang: GxLang.en, withTrack: false));

  testWidgets('MATRIX up-next sheet with a missing file', (tester) async {
    await cell(tester, 'sheet_missing', sheet: true, missingAfter: true);
  });

  // The sheet, in the states its queue can be in.
  for (final lang in [GxLang.en, GxLang.ar]) {
    for (final q in [0, 1, 40]) {
      testWidgets('MATRIX up-next sheet queue=$q ${lang.name}', (tester) async {
        await cell(
          tester,
          'sheet_$q',
          lang: lang,
          withTrack: q > 0,
          queue: q,
          sheet: true,
        );
      });
    }
  }
}
