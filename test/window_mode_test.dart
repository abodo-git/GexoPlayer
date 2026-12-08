// ignore_for_file: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/window_mode.dart';

import 'support.dart';

/// Each mode says how small its window may get. A floor that nothing applies
/// is not a floor: the window can be dragged under it and the layout that the
/// floor was measured for never happens. These read the number, then make the
/// app use it.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  group('the floors', () {
    for (final mode in GxWindowMode.values) {
      test('${mode.name} has a floor inside its own default size', () {
        final floor = mode.minimumSize;
        final def = mode.defaultSize;
        expect(floor.width, greaterThan(0));
        expect(floor.height, greaterThan(0));
        expect(floor.width, lessThanOrEqualTo(def.width),
            reason: '${mode.name} cannot open at its own size');
        expect(floor.height, lessThanOrEqualTo(def.height),
            reason: '${mode.name} cannot open at its own size');
      });
    }
  });

  group('the window is told the floor', () {
    testWidgets('a mode switch sets the floor before it resizes', (
      tester,
    ) async {
      final port = FakeFramePort();
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            frame: port,
          ),
        ),
      );
      await tester.pump();
      port.calls.clear();
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();

      final floor = GxWindowMode.full.next.minimumSize;
      final def = GxWindowMode.full.next.defaultSize;
      final floorCall =
          'floor:${floor.width.round()}x${floor.height.round()}';
      final sizeCall = 'size:${def.width.round()}x${def.height.round()}';
      expect(port.calls, contains(floorCall),
          reason: 'the window was never told how small it may get');
      expect(port.calls, contains(sizeCall));
      expect(
        port.calls.indexOf(floorCall),
        lessThan(port.calls.indexOf(sizeCall)),
        reason: 'the floor has to come down before the window shrinks',
      );
    });
  });

  group('the toolbar buttons', () {
    testWidgets('the dash is drawn before the X', (tester) async {
      GxL10n.lang = GxLang.en;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            frame: FakeFramePort(),
          ),
        ),
      );
      await tester.pump();
      final dash = tester.getRect(
        find.byKey(const ValueKey('window-minimize')),
      );
      final x = tester.getRect(find.byKey(const ValueKey('window-close')));
      // In English the row reads left to right, so the dash sits first.
      expect(
        dash.center.dx,
        lessThan(x.center.dx),
        reason: 'the X reads before the dash',
      );
      expect(dash.center.dy, closeTo(x.center.dy, 1),
          reason: 'the two buttons are not on one line');
    });
  });

  group('the layout at each floor', () {
    for (final mode in GxWindowMode.values) {
      for (final ar in [true, false]) {
        testWidgets('${mode.name} at its floor, ${ar ? "ar" : "en"}', (
          tester,
        ) async {
          GxL10n.lang = ar ? GxLang.ar : GxLang.en;
          tester.view.physicalSize = const Size(1200, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          final port = FakeFramePort();
          final errors = <String>[];
          final prev = FlutterError.onError;
          FlutterError.onError = (d) =>
              errors.add(d.exceptionAsString().split('\n').first);
          try {
            await tester.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                home: PlayerPage(
                  backend: FakeBackend(),
                  persist: false,
                  initialTracks: demoTracks(),
                  frame: port,
                ),
              ),
            );
            await tester.pump();
            final taps = switch (mode) {
              GxWindowMode.full => 0,
              GxWindowMode.mini => 1,
              GxWindowMode.medium => 2,
            };
            for (var i = 0; i < taps; i++) {
              await tester.tap(find.byKey(const ValueKey('mini-toggle')));
              await tester.pump();
            }
            tester.view.physicalSize = mode.minimumSize;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          } finally {
            FlutterError.onError = prev;
          }
          final overflows = errors
              .where((e) => e.toLowerCase().contains('overflow'))
              .toList();
          expect(
            overflows,
            isEmpty,
            reason: 'the floor for ${mode.name} overflows its own layout: '
                '${overflows.join(" / ")}',
          );
        });
      }
    }
  });
}
