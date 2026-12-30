import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A sheet must not strand the user: an informational sheet has to close on a
/// drag from its top edge, a scrim tap, the back gesture and Escape.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);
  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  Future<void> pumpPlayer(
    WidgetTester tester, {
    Size size = const Size(420, 820),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(cover: cover),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Open a sheet from the player's overflow menu.
  Future<void> openFromMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip(tr('Menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr(item)).last);
    await tester.pumpAndSettle();
  }

  Future<void> dragHandleDown(WidgetTester tester) async {
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget, reason: 'no sheet is open');
    final rect = tester.getRect(sheet);
    final width = tester.view.physicalSize.width;
    // A pull has to be long enough for the sheet's own threshold, and the
    // settings panel now opens at the window's height: a fixed 400 was under
    // the half of 820 that a full-height sheet asks for.
    final pull = rect.height * 0.7;
    await tester.dragFrom(Offset(width / 2, rect.top + 16), Offset(0, pull));
    await tester.pumpAndSettle();
  }

  final sheets = <String, Future<void> Function(WidgetTester)>{
    'settings': (t) => openFromMenu(t, 'Settings'),
    'appearance': (t) => openFromMenu(t, 'Appearance'),
    'shortcuts': (t) => openFromMenu(t, 'Keyboard shortcuts'),
  };

  for (final e in sheets.entries) {
    testWidgets('${e.key} sheet closes on a drag from its top edge', (
      tester,
    ) async {
      await pumpPlayer(tester);
      await e.value(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      await dragHandleDown(tester);
      expect(find.byType(BottomSheet), findsNothing);
    });
  }

  testWidgets('playlists sheet closes on a drag from its top edge', (
    tester,
  ) async {
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await dragHandleDown(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a tall sheet still closes on a drag from its top edge', (
    tester,
  ) async {
    // 320x568 is where a scroll-controlled sheet covers the whole screen, so
    // the barrier is not reachable and the handle is the only way out.
    await pumpPlayer(tester, size: const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    await dragHandleDown(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });
  // Class B sheets are informational or apply immediately, so every standard
  // dismissal has to work: the scrim, the back gesture, and Escape.
  testWidgets('an informational sheet closes on a scrim tap', (tester) async {
    await pumpPlayer(tester);
    await openFromMenu(tester, 'Settings');
    expect(find.byType(BottomSheet), findsOneWidget);
    final top = tester.getRect(find.byType(BottomSheet)).top;
    await tester.tapAt(Offset(tester.view.physicalSize.width / 2, top - 40));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('an informational sheet closes on Escape', (tester) async {
    await pumpPlayer(tester);
    await openFromMenu(tester, 'Settings');
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('an informational sheet closes on a back gesture', (
    tester,
  ) async {
    await pumpPlayer(tester);
    await openFromMenu(tester, 'Settings');
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });
}
