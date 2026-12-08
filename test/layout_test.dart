import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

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
              '$dir/layout_${e.value.width.toInt()}x${e.value.height.toInt()}.png',
            );
          }
        });
      }
    }
  }
}
