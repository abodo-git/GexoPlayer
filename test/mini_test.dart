import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  test('mini persists and defaults off', () {
    expect(GxPlayerState().mini, false);
    final s = GxPlayerState()..mini = true;
    expect(GxPlayerState.fromJson(s.toJson()).mini, true);
    expect(GxPlayerState.fromJson({'mini': 'yes'}).mini, false);
  });

  testWidgets(
    'mini mode hides the playlist, keeps transport, and toggles back',
    (tester) async {
      tester.view.physicalSize = const Size(420, 820);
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
              initialTracks: demoTracks(
                cover: File('test/fixtures/cover.png').readAsBytesSync(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Trio \u00b7 Amber'), findsNothing);
      expect(find.byTooltip(tr('Next')), findsOneWidget);
      expect(find.byTooltip(tr('Search (Ctrl+F)')), findsNothing);
      final dir = Platform.environment['SHOTS_DIR'];
      if (dir != null) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
        await savePng(tester, key, p.join(dir, 'mini_mode.png'));
      }
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
    },
  );
}
