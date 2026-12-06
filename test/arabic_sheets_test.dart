import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/shortcuts_sheet.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

bool _hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  /// Key names are physical: they are the same on every keyboard, so they stay
  /// in Latin. Anything else in the keys column is copy and has to translate.
  const physicalKeys = {
    'Space',
    'N / P',
    'Left / Right',
    'Shift + Left / Right',
    'Up / Down',
    'Ctrl + Up / Down',
    'Delete',
    'Tap a row, Ctrl + Up / Down',
    'Tap a row, Delete',
    'M',
    'S',
    'R',
    'Ctrl + F  or  /',
    'Esc',
  };

  testWidgets('every shortcuts row is translated in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    for (final r in GxShortcutsSheet.rows) {
      expect(
        _hasArabic(tr(r[1])),
        isTrue,
        reason: 'the row "${r[1]}" has no Arabic description',
      );
      if (!physicalKeys.contains(r[0])) {
        expect(
          _hasArabic(tr(r[0])),
          isTrue,
          reason:
              '"${r[0]}" is in the keys column but is English copy, not the '
              'name of a key',
        );
      }
    }
  });

  testWidgets('the shortcuts sheet draws that in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            backgroundColor: modernPalette.windowBg,
            body: Center(
              child: TextButton(
                onPressed: () => GxShortcutsSheet.show(c, modernPalette),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // The last rows are below the fold of a sheet that opens at 70%.
    await tester.scrollUntilVisible(
      find.text('مفاتيح الوسائط'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Media keys'), findsNothing);
    expect(find.text('مفاتيح الوسائط'), findsOneWidget);
    expect(find.text('Play, pause, next, previous, stop'), findsNothing);
    expect(
      find.text('تشغيل، إيقاف مؤقت، التالي، السابق، إيقاف'),
      findsOneWidget,
    );
  });

  testWidgets('the equalizer says on and off in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            backgroundColor: modernPalette.windowBg,
            body: Center(
              child: TextButton(
                onPressed: () => GxEqSheet.show(
                  c,
                  engine: engine,
                  palette: modernPalette,
                  onChanged: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('ON'), findsNothing);
    expect(find.text('OFF'), findsNothing);
    expect(find.text('إيقاف'), findsWidgets);
  });

  testWidgets('the equalizer keeps bass on the left in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            backgroundColor: modernPalette.windowBg,
            body: Center(
              child: TextButton(
                onPressed: () => GxEqSheet.show(
                  c,
                  engine: engine,
                  palette: modernPalette,
                  onChanged: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // A frequency axis is physical: low on the left in every language.
    final low = tester.getRect(find.text('60'));
    final high = tester.getRect(find.text('16K'));
    expect(low.center.dx, lessThan(high.center.dx));
  });
}
