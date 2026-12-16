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
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  test('tr falls back to English and translates known strings', () {
    GxL10n.lang = GxLang.en;
    expect(tr('Next'), 'Next');
    GxL10n.lang = GxLang.ar;
    expect(tr('Next'), 'التالي');
    expect(tr('Some unknown string'), 'Some unknown string');
  });

  test('language persists, bad value falls back to English', () {
    final s = GxPlayerState()..lang = GxLang.ar;
    expect(GxPlayerState.fromJson(s.toJson()).lang, GxLang.ar);
    expect(GxPlayerState.fromJson({'lang': 'xx'}).lang, GxLang.en);
  });

  testWidgets('settings sheet switches to Arabic with RTL, and back', (
    tester,
  ) async {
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
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lang-ar')));
    await tester.pumpAndSettle();
    expect(GxL10n.lang, GxLang.ar);
    expect(find.text('عرض الوقت المتبقي'), findsOneWidget);
    final dir = Platform.environment['SHOTS_DIR'];
    if (dir != null) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      await savePng(tester, key, p.join(dir, 'arabic_settings.png'));
    }
    // RTL applied to the page.
    final d = tester.widget<Directionality>(
      find
          .descendant(
            of: find.byType(PlayerPage),
            matching: find.byType(Directionality),
          )
          .first,
    );
    expect(d.textDirection, TextDirection.rtl);
    await tester.tap(find.byKey(const ValueKey('lang-en')));
    await tester.pumpAndSettle();
    expect(find.text('Show remaining time'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('show-remaining')));
    await tester.pumpAndSettle();
  });
}
