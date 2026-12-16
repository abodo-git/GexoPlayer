import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  setUp(() => GxL10n.lang = GxLang.ar);
  tearDown(() => GxL10n.lang = GxLang.en);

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
      tester.view.physicalSize = const Size(360, 320);
      await tester.pumpAndSettle();
      expect(find.text('Alpha Trio \u00b7 Amber'), findsNothing);
      expect(find.byTooltip(tr('Next')), findsOneWidget);
      expect(tester.takeException(), isNull);
      final mute = tester.getRect(find.byTooltip(tr('Mute (M)')));
      expect(mute.bottom, lessThanOrEqualTo(320));
      expect(mute.top, greaterThanOrEqualTo(0));
      final play = tester.getRect(find.byTooltip(tr('Play')));
      expect(play.height, greaterThanOrEqualTo(48));
      for (final f in [find.byType(Slider).first, find.byType(Slider).last]) {
        final r = tester.getRect(f);
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(320));
      }
      // At 360 wide in mini mode the strip is too narrow for artist and album
      // together, so it draws the artist alone rather than a separator with
      // nothing after it. What this case is about is the run's direction and
      // its truncation, which hold either way.
      final metadata = tester.widget<Text>(
        find.textContaining('Gexo Quartet').first,
      );
      expect(metadata.textDirection, TextDirection.ltr);
      expect(metadata.overflow, TextOverflow.ellipsis);
      expect(find.byTooltip(tr('Search (Ctrl+F)')), findsNothing);
      final dir = Platform.environment['SHOTS_DIR'];
      if (dir != null) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
        await savePng(tester, key, p.join(dir, 'mini_compact_ar.png'));
      }
      tester.view.physicalSize = const Size(420, 820);
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Alpha Trio \u00b7 Amber'), findsOneWidget);
    },
  );
}
