import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/core/strings.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  testWidgets('mini sizes itself from the layout, and settles', (tester) async {
    tester.view.physicalSize = const Size(760, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final frame = FakeFramePort();
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            frame: frame,
            persist: false,
            initialTracks: demoTracks(
              cover: File('test/fixtures/cover.png').readAsBytesSync(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mini-toggle')));
    await tester.pumpAndSettle();

    final sizes = frame.calls.where((c) => c.startsWith('size:')).toList();
    expect(sizes.length, greaterThanOrEqualTo(2),
        reason: 'mini should ask for a size once the layout exists');
    final height = double.parse(sizes.last.split('x').last);
    // The first call is the mode switch itself; the ones after it are the fit,
    // and they must agree with each other or the window and the layout are
    // chasing each other the way they did when the compact row was chosen by
    // height.
    expect(sizes.skip(1).map((s) => s.split('x').last).toSet().length, 1,
        reason: 'the fitted height moved after being applied: $sizes');

    tester.view.physicalSize = Size(760, height);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final art = tester.getRect(find.byType(Image).first);
    final seek = tester.getRect(find.byKey(const ValueKey('seek-slider')));
    final play = tester.getRect(find.byTooltip(tr('Play')));
    expect(seek.top - art.bottom, lessThanOrEqualTo(16.0),
        reason: 'dead band between the track row and the seek bar');
    expect(play.bottom, lessThanOrEqualTo(height + 0.5));

    final dir = Platform.environment['SHOTS_DIR'];
    if (dir != null) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      await savePng(tester, key, p.join(dir, 'mini_fitted.png'));
    }
  });
}
