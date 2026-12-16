import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

import 'package:path/path.dart' as p;

void main() {
  setUpAll(loadTestFonts);

  test('every theme has a palette; light is the only light one', () {
    for (final m in GxThemeMode.values) {
      final p = paletteFor(m);
      expect(p.name, isNotEmpty);
      expect(p.light, m == GxThemeMode.light);
    }
    expect(
      GxThemeMode.values.map((m) => paletteFor(m).name).toSet().length,
      GxThemeMode.values.length,
    );
  });

  test('a disabled text button is dim but still legible', () {
    // The playlist editor greys out its bulk actions behind a filter and says
    // why. A grey that cannot be read is the same as a control that vanished,
    // so check the tone the theme hands a disabled button against every
    // surface it can sit on.
    for (final m in GxThemeMode.values) {
      final p = paletteFor(m);
      final t = p.material();
      final disabled = t.textButtonTheme.style!.foregroundColor!.resolve({
        WidgetState.disabled,
      });
      expect(disabled, isNotNull, reason: '${p.name} has no disabled tone');
      for (final bg in [p.windowBg, p.panelBg]) {
        final painted = Color.alphaBlend(disabled!, bg);
        expect(
          contrastRatio(painted, bg),
          greaterThanOrEqualTo(4.5),
          reason:
              '${p.name}: disabled label on ${bg == p.windowBg ? 'window' : 'panel'}',
        );
        // And it still reads as off: clearly quieter than a live label.
        expect(contrastRatio(painted, bg), lessThan(contrastRatio(p.text, bg)));
      }
    }
  });

  test('accent override changes accent and selection tint only', () {
    final base = paletteFor(GxThemeMode.ocean);
    final p = paletteFor(GxThemeMode.ocean, accent: 0xFFEC407A);
    expect(p.accent, const Color(0xFFEC407A));
    expect(p.windowBg, base.windowBg);
    expect(p.playlistSelectedBg, isNot(base.playlistSelectedBg));
  });

  test('theme and accent persist; bad values fall back', () {
    final s = GxPlayerState()
      ..theme = GxThemeMode.sunset
      ..accent = 0xFF26C6DA;
    final back = GxPlayerState.fromJson(s.toJson());
    expect(back.theme, GxThemeMode.sunset);
    expect(back.accent, 0xFF26C6DA);
    expect(
      GxPlayerState.fromJson({'theme': 'neon', 'accent': 'red'}).theme,
      GxThemeMode.modern,
    );
    expect(GxPlayerState.fromJson({'accent': 'red'}).accent, isNull);
    expect(
      GxPlayerState.fromJson({'accent': 0x00112233}).accent,
      0xFF112233,
    ); // opaque
  });

  Future<GlobalKey> pump(WidgetTester tester) async {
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
    return key;
  }

  /// Opens the appearance sheet from wherever the header keeps it: the palette
  /// button on wide windows, the overflow menu on narrow ones.
  Future<void> openAppearance(WidgetTester tester) async {
    if (find.byTooltip(tr('Appearance')).evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip(tr('Appearance')));
    } else {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Appearance')));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('appearance sheet switches theme and accent', (tester) async {
    await pump(tester);
    await openAppearance(tester);
    await tester.tap(find.byKey(const ValueKey('theme-light')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('accent-${accentChoices[5]}')));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.body, isNotNull);
    final theme = Theme.of(tester.element(find.byType(Scaffold).first));
    expect(theme.brightness, Brightness.light);
    // Primary is the readable tone derived from the chosen accent, not the
    // raw swatch (a11y suite holds the 4.5:1 line).
    expect(
      theme.colorScheme.primary,
      lightPalette.withAccent(Color(accentChoices[5])).accentText,
    );
    await tester.tap(find.byKey(const ValueKey('accent-default')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.primary,
      lightPalette.accentText,
    );
  });

  testWidgets('appearance sheet inherits the Arabic reading direction', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await pump(tester);
    await openAppearance(tester);
    expect(
      Directionality.of(tester.element(find.text(tr('Theme')))),
      TextDirection.rtl,
    );
  });

  final dir = Platform.environment['SHOTS_DIR'];
  for (final m in [GxThemeMode.light, GxThemeMode.ocean]) {
    testWidgets('screenshot ${m.name}', (tester) async {
      final key = await pump(tester);
      await openAppearance(tester);
      await tester.tap(find.byKey(ValueKey('theme-${m.name}')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      await savePng(tester, key, p.join(dir!, 'theme_${m.name}_sheet.png'));
    }, skip: dir == null);
  }
}
