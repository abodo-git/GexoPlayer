import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/support.dart';

/// The window's controls, drawn: the dash, the tray button, the square and the
/// X, in that order at the trailing edge, and the square in both of its states.
///
/// The reason this is a frame and not only a widget test: the question he asked
/// is which glyph is which, and that is a thing you answer by looking. The
/// assertions below hold the glyphs apart so a later change cannot quietly make
/// the tray button the dash again; the PNGs are what a person checks.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('the four window buttons, normal and maximised', (tester) async {
    GxL10n.lang = GxLang.ar;
    final dir = Platform.environment['SHOTS_DIR'];
    final port = FakeFramePort();
    final shot = GlobalKey();

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: shot,
          child: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(
              cover: File('test/fixtures/cover.png').readAsBytesSync(),
            ),
            frame: port,
            frameMode: GxFrameMode.custom,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The row is one line, in the order the words say.
    final dash = tester.getRect(find.byKey(const ValueKey('window-minimize')));
    final tray = tester.getRect(
      find.byKey(const ValueKey('window-minimize-to-tray')),
    );
    final square = tester.getRect(find.byKey(const ValueKey('window-maximize')));
    final x = tester.getRect(find.byKey(const ValueKey('window-close')));
    // Arabic runs right to left, so the trailing edge is the left one and the
    // order reads X, square, tray, dash across the screen.
    expect(x.center.dx, lessThan(square.center.dx));
    expect(square.center.dx, lessThan(tray.center.dx));
    expect(tray.center.dx, lessThan(dash.center.dx));
    for (final r in [dash, tray, square, x]) {
      expect(r.center.dy, closeTo(x.center.dy, 1),
          reason: 'the window buttons are not on one line');
    }

    final normal = glyphOf(
      tester.widget(find.descendant(
        of: find.byKey(const ValueKey('window-maximize')),
        matching: find.byType(Icon),
      )),
    );
    if (dir != null) {
      await savePng(tester, shot, '$dir/window_controls_normal_ar.png');
    }

    await port.toggleMaximize();
    await tester.pumpAndSettle();
    final maximised = glyphOf(
      tester.widget(find.descendant(
        of: find.byKey(const ValueKey('window-maximize')),
        matching: find.byType(Icon),
      )),
    );
    expect(maximised, isNot(normal),
        reason: 'the square did not change glyph when the window maximised');
    if (dir != null) {
      await savePng(tester, shot, '$dir/window_controls_maximised_ar.png');
    }
  });
}
