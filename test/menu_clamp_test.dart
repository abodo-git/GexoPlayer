// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'menu_clamp.dart';
import 'support.dart';

/// Every menu in the player, at the narrowest width the app supports and at a
/// wide one, in the app's Arabic direction. See test/menu_clamp.dart for why
/// this is shared rather than one menu's private check.
void main() {
  setUpAll(loadTestFonts);

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in const [Size(280, 700), Size(1100, 760)]) {
    final label = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('the playlists menu stays inside the window at $label', (
      tester,
    ) async {
      await pump(tester, size);
      await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
      await tester.pumpAndSettle();
      expectMenuInsideWindow(tester, find.byKey(const ValueKey('plmenu-clear')));
      expectMenuInsideWindow(
        tester,
        find.byKey(const ValueKey('plmenu-library')),
      );
    });

    testWidgets('the three-dot menu stays inside the window at $label', (
      tester,
    ) async {
      await pump(tester, size);
      await tester.tap(find.byKey(const ValueKey('more-menu-button')));
      await tester.pumpAndSettle();
      expectMenuInsideWindow(
        tester,
        find.byType(PopupMenuItem<String>),
      );
    });

    testWidgets('a queue row menu stays inside the window at $label', (
      tester,
    ) async {
      await pump(tester, size);
      final rowMenu = find.byTooltip('Track actions');
      expect(rowMenu, findsWidgets, reason: 'no queue row menu on screen');
      await tester.tap(rowMenu.first);
      await tester.pumpAndSettle();
      expectMenuInsideWindow(
        tester,
        find.byType(PopupMenuItem<String>),
      );
    });
  }

  test('the check rejects a menu that hangs off the edge', () {
    // The control: the numbers from the conversion that broke - a 580-wide menu
    // starting at -316 in a 280-wide window.
    const window = Rect.fromLTWH(0, 0, 280, 700);
    expect(
      () => expectRectInsideWindow(
        const Rect.fromLTWH(-316, 54, 580, 307),
        window,
      ),
      throwsA(isA<TestFailure>()),
      reason: 'the check accepted the menu that hung off the left edge',
    );
    expect(
      () => expectRectInsideWindow(
        const Rect.fromLTWH(4, 54, 270, 307),
        window,
      ),
      returnsNormally,
    );
  });
}
