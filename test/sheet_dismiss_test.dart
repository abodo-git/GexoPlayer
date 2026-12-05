import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// A sheet must not strand the user. Dragging its handle has to close it even
/// when the body is a scroll view that swallows the drag, and tapping the
/// barrier has to close it whenever the barrier is reachable.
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

  /// The handle is the one strip a scrollable body cannot swallow, so a sheet
  /// without it has no guaranteed way out. Assert it exists, then use it.
  void expectHandle(WidgetTester tester) {
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(
      sheet.showDragHandle,
      isTrue,
      reason: 'sheet has no drag handle, so nothing guarantees a way out',
    );
  }

  Future<void> dragHandleDown(WidgetTester tester) async {
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget, reason: 'no sheet is open');
    final top = tester.getRect(sheet).top;
    final width = tester.view.physicalSize.width;
    await tester.dragFrom(Offset(width / 2, top + 16), const Offset(0, 400));
    await tester.pumpAndSettle();
  }

  final sheets = <String, Future<void> Function(WidgetTester)>{
    'settings': (t) => openFromMenu(t, 'Settings'),
    'appearance': (t) => openFromMenu(t, 'Appearance'),
    'shortcuts': (t) => openFromMenu(t, 'Keyboard shortcuts'),
  };

  for (final e in sheets.entries) {
    testWidgets('${e.key} sheet closes by dragging its handle', (tester) async {
      await pumpPlayer(tester);
      await e.value(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expectHandle(tester);
      await dragHandleDown(tester);
      expect(find.byType(BottomSheet), findsNothing);
    });
  }

  testWidgets('playlists sheet closes by dragging its handle', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expectHandle(tester);
    await dragHandleDown(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('a tall sheet still closes by dragging its handle', (
    tester,
  ) async {
    // 320x568 is where a scroll-controlled sheet covers the whole screen, so
    // the barrier is not reachable and the handle is the only way out.
    await pumpPlayer(tester, size: const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    expectHandle(tester);
    await dragHandleDown(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });
}
