import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/tray.dart';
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

  group('the window buttons', () {
    Future<FakeFramePort> pumpToolbar(
      WidgetTester tester, {
      GxTrayController? tray,
    }) async {
      final port = FakeFramePort();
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
            frame: port,
            tray: tray,
          ),
        ),
      );
      await tester.pump();
      return port;
    }

    Rect rectOf(WidgetTester tester, String key) =>
        tester.getRect(find.byKey(ValueKey(key)));

    IconData glyphOf(WidgetTester tester, String key) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Icon),
          ),
        )
        .icon!;

    testWidgets('the four buttons read dash, tray, square, X', (tester) async {
      GxL10n.lang = GxLang.en;
      await pumpToolbar(tester);
      final dash = rectOf(tester, 'window-minimize');
      final tray = rectOf(tester, 'window-minimize-to-tray');
      final square = rectOf(tester, 'window-maximize');
      final x = rectOf(tester, 'window-close');
      // In English the row reads left to right, so the order on screen is the
      // order he asked for: the dash, then the tray button, then the square,
      // then the X.
      expect(dash.center.dx, lessThan(tray.center.dx),
          reason: 'the tray button reads before the dash');
      expect(tray.center.dx, lessThan(square.center.dx),
          reason: 'the square is not between the tray button and the X');
      expect(square.center.dx, lessThan(x.center.dx),
          reason: 'the square reads after the X');
      // The square is immediately before the X: no control between them.
      expect(square.right, closeTo(x.left, 4),
          reason: 'the square is not the button next to the X');
      for (final r in [dash, tray, square, x]) {
        expect(r.center.dy, closeTo(x.center.dy, 1),
            reason: 'the four window buttons are not on one line');
      }
    });

    testWidgets('the tray button is not the dash, in glyph or in label', (
      tester,
    ) async {
      // The one thing he asked for first: the tray button has to be its own
      // button with its own icon, not the dash doing a second job.
      GxL10n.lang = GxLang.ar;
      await pumpToolbar(tester);
      expect(glyphOf(tester, 'window-minimize'), Icons.remove);
      expect(glyphOf(tester, 'window-minimize-to-tray'), Icons.arrow_downward);
      expect(glyphOf(tester, 'window-minimize-to-tray'),
          isNot(glyphOf(tester, 'window-minimize')),
          reason: 'the two minimise buttons draw the same icon');
      // Arabic, because that is what he reads: four labels, four meanings.
      const labels = <String, String>{
        'window-minimize': 'تصغير',
        'window-minimize-to-tray': 'تصغير إلى منطقة الإشعارات',
        'window-maximize': 'تكبير',
        'window-close': 'إغلاق',
      };
      for (final e in labels.entries) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(e.key)),
            matching: find.byTooltip(e.value),
          ),
          findsOneWidget,
          reason: '${e.key} does not carry its own label: ${e.value}',
        );
      }
      final unique = labels.values.toSet();
      expect(unique, hasLength(labels.length),
          reason: 'two window buttons share a label: $labels');
    });

    testWidgets('the dash minimises to the taskbar, the tray button hides', (
      tester,
    ) async {
      GxL10n.lang = GxLang.en;
      final icon = FakeTrayIcon();
      final window = FakeWindowPort();
      final tray = GxTrayController(tray: icon, window: window);
      final port = await pumpToolbar(tester, tray: tray);

      await tester.tap(find.byKey(const ValueKey('window-minimize')));
      await tester.pump();
      expect(port.calls, contains('minimize'),
          reason: 'the dash did not minimise the window: ${port.calls}');
      expect(window.hides, 0,
          reason: 'the dash hid the window to the tray instead of minimising '
              'it: ${port.calls}');

      port.calls.clear();
      await tester.tap(find.byKey(const ValueKey('window-minimize-to-tray')));
      await tester.pump();
      expect(window.hides, 1,
          reason: 'the tray button did not hide the window to the tray');
      expect(port.calls, isNot(contains('minimize')),
          reason: 'the tray button minimised instead of hiding: ${port.calls}');
    });

    testWidgets('the square maximises, then restores, and says which', (
      tester,
    ) async {
      GxL10n.lang = GxLang.en;
      final port = await pumpToolbar(tester);
      expect(glyphOf(tester, 'window-maximize'), Icons.crop_square);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('window-maximize')),
          matching: find.byTooltip('Maximise'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('window-maximize')));
      await tester.pumpAndSettle();
      expect(port.calls, contains('toggleMaximize'));
      expect(glyphOf(tester, 'window-maximize'), Icons.filter_none,
          reason: 'the square did not turn into the restore glyph');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('window-maximize')),
          matching: find.byTooltip('Restore'),
        ),
        findsOneWidget,
        reason: 'a maximised window whose square still says Maximise',
      );

      await tester.tap(find.byKey(const ValueKey('window-maximize')));
      await tester.pumpAndSettle();
      expect(glyphOf(tester, 'window-maximize'), Icons.crop_square,
          reason: 'restoring did not put the maximise glyph back');
    });

    test('each button has a label, and the square follows the window', () {
      for (final lang in GxLang.values) {
        GxL10n.lang = lang;
        final labels = {
          for (final b in GxWindowButton.values)
            b: windowButtonTooltip(b, maximized: false),
        };
        expect(labels.values.toSet(), hasLength(GxWindowButton.values.length),
            reason: 'two window buttons share a label in ${lang.name}: $labels');
        expect(windowButtonTooltip(GxWindowButton.maximize), isNot(
            windowButtonTooltip(GxWindowButton.maximize, maximized: true)),
            reason: 'the square says the same thing maximised and not');
      }
      GxL10n.lang = GxLang.ar;
      expect(windowButtonTooltip(GxWindowButton.minimizeToTray),
          'تصغير إلى منطقة الإشعارات');
      expect(windowButtonTooltip(GxWindowButton.maximize), 'تكبير');
      expect(windowButtonTooltip(GxWindowButton.maximize, maximized: true),
          'استعادة');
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
