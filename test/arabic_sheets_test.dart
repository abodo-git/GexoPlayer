import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/equalizer.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/shortcuts_sheet.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

bool _hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// How the sheet draws a key: one unbreakable, left-to-right run.
String _keyLabel(String key) => '\u2066${key.replaceAll(' ', '\u00A0')}\u2069';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext) sheet,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            backgroundColor: modernPalette.windowBg,
            body: Center(
              child: TextButton(
                onPressed: () => sheet(c),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('every shortcuts description is translated', (tester) async {
    GxL10n.lang = GxLang.ar;
    for (final r in GxShortcutsSheet.rows) {
      expect(
        _hasArabic(tr(r[1])),
        isTrue,
        reason: 'the row "${r[1]}" has no Arabic description',
      );
    }
  });

  testWidgets('no two rows say the same thing', (tester) async {
    GxL10n.lang = GxLang.ar;
    // Two rows for one key are fine - Delete does two jobs - but only if the
    // descriptions name the difference. Both once collapsed to "القائمة".
    final seen = <String>{};
    for (final r in GxShortcutsSheet.rows) {
      final d = tr(r[1]);
      expect(
        seen.add(d),
        isTrue,
        reason: 'two rows share the description "$d"',
      );
    }
  });

  testWidgets('the two Delete rows are told apart by their section', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    // The container used to be repeated inside each row's sentence, so the same
    // chord appeared twice in one flat column with two long descriptions. The
    // sheet is grouped now, and the heading is what tells a reader which list a
    // Delete row is about - so the heading is what has to be in Arabic.
    final sections = <String, List<String>>{
      for (final s in GxShortcutsSheet.sections)
        s[0] as String: [for (final r in s[1] as List<List<String>>) r[0]],
    };
    expect(sections['In the queue'], contains('Delete'));
    expect(sections['In the playlist editor'], contains('Delete'));
    expect(tr('In the queue'), contains('قائمة الانتظار'));
    expect(tr('In the playlist editor'), contains('قائمة التشغيل'));
  });

  testWidgets('a key is drawn as one left-to-right token, never translated', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    await open(tester, (c) {
      GxShortcutsSheet.show(c, modernPalette);
    });
    await tester.scrollUntilVisible(
      find.text(_keyLabel('Media keys')),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    for (final r in GxShortcutsSheet.rows) {
      final f = find.text(_keyLabel(r[0]));
      // A chord can appear twice (Delete does two jobs); each drawing is
      // checked the same way.
      expect(f, findsWidgets, reason: 'the key "${r[0]}" is not drawn as-is');
      for (final t in tester.widgetList<Text>(f)) {
        // One token: no wrapping, and its own direction inside an Arabic page.
        expect(t.maxLines, 1, reason: 'the chord "${r[0]}" may wrap');
        expect(t.softWrap, isFalse);
        expect(t.textDirection, TextDirection.ltr);
      }
      for (var i = 0; i < f.evaluate().length; i++) {
        expect(
          tester.getRect(f.at(i)).height,
          lessThan(24),
          reason: 'the chord "${r[0]}" took more than one line',
        );
      }
    }
  });

  testWidgets('the shortcuts sheet says what a key does, in Arabic', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    await open(tester, (c) {
      GxShortcutsSheet.show(c, modernPalette);
    });
    await tester.scrollUntilVisible(
      find.text(_keyLabel('Media keys')),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('تشغيل، إيقاف، التالي، السابق'), findsOneWidget);
    // Nothing in the keys column was translated.
    expect(find.text('حذف'), findsNothing);
  });

  testWidgets('the equalizer says on and off in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await open(tester, (c) {
      GxEqSheet.show(
        c,
        engine: engine,
        palette: modernPalette,
        onChanged: () {},
      );
    });
    expect(find.text('ON'), findsNothing);
    expect(find.text('OFF'), findsNothing);
    expect(find.text('إيقاف'), findsWidgets);
  });

  testWidgets('every equalizer preset name is translated', (tester) async {
    GxL10n.lang = GxLang.ar;
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await open(tester, (c) {
      GxEqSheet.show(
        c,
        engine: engine,
        palette: modernPalette,
        onChanged: () {},
      );
    });
    for (final name in GxEq.presets.keys) {
      expect(
        _hasArabic(tr(name)),
        isTrue,
        reason: 'the preset "$name" has no Arabic name',
      );
      expect(find.text(tr(name)), findsOneWidget);
    }
  });

  testWidgets('the equalizer keeps bass on the left in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await open(tester, (c) {
      GxEqSheet.show(
        c,
        engine: engine,
        palette: modernPalette,
        onChanged: () {},
      );
    });
    final low = tester.getRect(find.text('60'));
    final high = tester.getRect(find.text('16K'));
    expect(low.center.dx, lessThan(high.center.dx));
  });
}
