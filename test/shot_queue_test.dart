import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

Future<GlobalKey> pump(
  WidgetTester tester,
  Size size,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    ),
  );
  await tester.pump();
  return key;
}

void main() {
  setUpAll(loadTestFonts);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  testWidgets('selection mode at 420 wide', (tester) async {
    final key = await pump(tester, const Size(420, 820));
    await tester.longPress(find.text('Gexo Quartet - Blue Hour'));
    await tester.pump();
    await tester.tap(find.text('Neon Harbor - Night Drive'));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/queue_select_420.png');
    }
  }, skip: dir.isEmpty);

  testWidgets('selection mode at 320 wide', (tester) async {
    final key = await pump(tester, const Size(320, 640));
    await tester.longPress(find.text('Gexo Quartet - Blue Hour'));
    await tester.pump();
    await tester.tap(find.text('Neon Harbor - Night Drive'));
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/queue_select_320.png');
    }
  }, skip: dir.isEmpty);

  testWidgets('row menu open at 1000 wide', (tester) async {
    final key = await pump(tester, const Size(1000, 700));
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await tester.pumpAndSettle();
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/queue_menu_1000.png');
    }
  }, skip: dir.isEmpty);
}
