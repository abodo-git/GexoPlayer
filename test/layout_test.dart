import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// Pumps the player at awkward sizes and fails on any layout overflow.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  final sizes = {
    'tiny phone 320x568': const Size(320, 568),
    'phone 360x640': const Size(360, 640),
    'wide desktop 1280x720': const Size(1280, 720),
    'narrow tall 280x700': const Size(280, 700),
  };
  final dir = Platform.environment['SHOTS_DIR'];

  for (final e in sizes.entries) {
    for (final scale in [1.0, 1.6]) {
      for (final ar in [false, true]) {
        testWidgets('${e.key} text x$scale ${ar ? 'ar' : 'en'} has no overflow', (
          tester,
        ) async {
          if (ar) GxL10n.lang = GxLang.ar;
          tester.view.physicalSize = e.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          final key = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: key,
              child: MediaQuery(
                data: MediaQueryData(
                  size: e.value,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  home: PlayerPage(
                    backend: FakeBackend(),
                    persist: false,
                    initialTracks: demoTracks(
                      cover: File('test/fixtures/cover.png').readAsBytesSync(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (dir != null && scale == 1.6 && !ar) {
            await tester.runAsync(
              () => Future.delayed(const Duration(milliseconds: 150)),
            );
            await tester.pumpAndSettle();
            await savePng(
              tester,
              key,
              p.join(dir, 'layout_${e.value.width.toInt()}x${e.value.height.toInt()}.png'),
            );
          }
        });
      }
    }
  }

  // The smallest window the app supports, at the largest text it supports, with
  // the queue in the state this pass created: nothing can play, so the strip
  // carries its longest sentence and the header carries a count instead of a
  // duration. Neither is in the matrix above - it stops at 1.6x and its tracks
  // all exist.
  for (final ar in [false, true]) {
    testWidgets('360x480 text x2 ${ar ? 'ar' : 'en'}: a dead queue still draws', (
      tester,
    ) async {
      if (ar) GxL10n.lang = GxLang.ar;
      tester.view.physicalSize = const Size(360, 480);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final dir = Directory.systemTemp.createTempSync('gx_layout_dead');
      addTearDown(() => deleteTestDir(dir));
      final gone = GxTrack(p.join(dir.path, 'gone.mp3'), 'Gone One')
        ..duration = const Duration(minutes: 1)
        ..metaLoaded = true
        ..missing = true;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            checkFiles: false,
            initialTracks: [gone],
          ),
        ),
      );
      await tester.pumpAndSettle();
      const win = Rect.fromLTWH(0, 0, 360, 480);
      void inside(String what, Finder f) {
        expect(f, findsWidgets, reason: '$what is not drawn at all');
        final r = tester.getRect(f.first);
        expect(win.intersect(r), r,
            reason: '$what is not fully inside the window: $r');
      }

      inside('the strip', find.byKey(const ValueKey('now-playing-slim')));
      inside('the queue header',
          find.byKey(const ValueKey('queue-total')));
      inside('the transport', find.byIcon(Icons.play_circle_fill));
      expect(tester.takeException(), isNull,
          reason: 'nothing overflowed at the smallest window and 2x text');
    });
  }
}
