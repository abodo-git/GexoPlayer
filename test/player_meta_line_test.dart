import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The artist-and-album line under the track's name.
///
/// It used to be one string with a two-line budget, so a narrow pane broke it
/// wherever the width ran out: at 1280x720 the album "Tone Poems" came out as
/// "Tone" / "Poems" under the title. A break is fine; a break inside a name is
/// not. These tests say which shape each width produces, and that no width
/// produces half a name.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester, Size size, double scale) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const joined = 'Gexo Quartet  \u00b7  Tone Poems';

  testWidgets('narrow, at 1.6x text, breaks at the separator, not inside a name', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 720), 1.6);
    expect(
      find.text(joined),
      findsNothing,
      reason: 'the joined line was expected not to fit this pane',
    );
    expect(find.text('Gexo Quartet'), findsOneWidget);
    expect(find.text('Tone Poems'), findsOneWidget);
    // Neither half of a broken name is on screen.
    expect(find.text('Tone'), findsNothing);
    expect(find.text('Poems'), findsNothing);
  });

  testWidgets('the same window at 1.0x text keeps it on one line', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 720), 1.0);
    expect(find.text(joined), findsOneWidget);
    expect(find.text('Gexo Quartet'), findsNothing);
  });

  testWidgets('the break still happens in the person\'s own script', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    await pump(tester, const Size(1280, 720), 1.6);
    expect(find.text('Gexo Quartet'), findsOneWidget);
    expect(find.text('Tone Poems'), findsOneWidget);
    expect(find.text('Tone'), findsNothing);
    expect(find.text('Poems'), findsNothing);
  });

  testWidgets('a queue row drops the artist below 360 wide', (tester) async {
    await pump(tester, const Size(320, 568), 1.0);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNothing);
    expect(find.text('Blue Hour'), findsWidgets);
  });

  testWidgets('a queue row drops the artist above 1.3x text', (tester) async {
    await pump(tester, const Size(420, 820), 1.6);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsNothing);
    expect(find.text('Blue Hour'), findsWidgets);
  });

  testWidgets('an ordinary phone keeps the artist', (tester) async {
    await pump(tester, const Size(420, 820), 1.0);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
  });

  testWidgets('a wide window keeps the artist', (tester) async {
    await pump(tester, const Size(1280, 720), 1.0);
    expect(find.text('Gexo Quartet \u00b7 Blue Hour'), findsOneWidget);
  });

  testWidgets('the strip drops the album before it leaves a dangling dot', (
    tester,
  ) async {
    await pump(tester, const Size(320, 568), 1.0);
    // One line with a one-line budget used to cut the pair to "Gexo Quartet ·"
    // - a separator with nothing after it.
    expect(find.text('Gexo Quartet'), findsWidgets);
    expect(find.textContaining('\u00b7  '), findsNothing);
  });

  testWidgets('the strip keeps artist and album when they fit', (tester) async {
    await pump(tester, const Size(1280, 720), 1.0);
    expect(find.text('Gexo Quartet  \u00b7  Tone Poems'), findsOneWidget);
  });
}
