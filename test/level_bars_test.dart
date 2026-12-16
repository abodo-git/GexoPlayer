import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/ui/level_bars.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  Future<StreamController<double>> pumpBars(
    WidgetTester tester, {
    double height = 30,
    int bars = 14,
  }) async {
    final c = StreamController<double>.broadcast();
    addTearDown(c.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF101010),
          body: Center(
            child: GxLevelBars(
              level: c.stream,
              bars: bars,
              height: height,
              color: const Color(0xFFB39DDB),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return c;
  }

  List<double> heights(WidgetTester tester, int bars) => [
    for (var i = 0; i < bars; i++)
      tester.getSize(find.byKey(ValueKey('level-bar-$i'))).height,
  ];

  testWidgets('silence keeps the strip on the floor, not at zero height', (
    tester,
  ) async {
    await pumpBars(tester);
    final h = heights(tester, 14);
    expect(h, hasLength(14));
    for (final v in h) {
      expect(v, greaterThanOrEqualTo(2), reason: 'the floor bar keeps the strip');
      expect(v, lessThanOrEqualTo(30));
    }
  });

  testWidgets('a loud level makes the bars taller than a quiet one', (
    tester,
  ) async {
    final c = await pumpBars(tester);

    c.add(0.2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final quiet = heights(tester, 14).reduce((a, b) => a > b ? a : b);

    c.add(0.95);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final loud = heights(tester, 14).reduce((a, b) => a > b ? a : b);

    expect(loud, greaterThan(quiet));
    expect(loud, lessThanOrEqualTo(30));
  });

  testWidgets('the strip draws and holds a level for a screenshot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 140);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    final c = StreamController<double>.broadcast();
    addTearDown(c.close);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: const Color(0xFF12121A),
            body: Center(
              child: GxLevelBars(
                level: c.stream,
                bars: 24,
                height: 60,
                color: const Color(0xFFB39DDB),
              ),
            ),
          ),
        ),
      ),
    );
    c.add(0.8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final dir = Platform.environment['SHOTS_DIR'];
    if (dir != null) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await savePng(tester, key, p.join(dir, 'level_bars.png'));
    }
  });
}
