// The Material library this app is built on is itself marked deprecated in
// the newest SDK; the whole app still imports it, so the test does too.
// ignore: deprecated_member_use
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

// A toast that reports something that already happened must then leave. The
// SDK's default does the opposite for a toast with an action: `persist` falls
// back to `action != null`, so the bar stays until it is tapped, and a SnackBar
// has no close control of its own. He photographed one sitting over the
// transport controls.
//
// The pumps are stepped on purpose. One big pump advances the clock past the
// entrance animation, and the dismiss timer is only started once that
// animation completes - so a single 10s pump reports "still there" for a bar
// that goes away properly.

Widget page() => MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: [GxTrack('/m/a.mp3', 'A')],
      ),
    );

Future<void> pumpSeconds(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  testWidgets('the helper asks for a bar that leaves', (tester) async {
    late SnackBar bar;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) {
        bar = gxActionSnackBar(
          ctx,
          content: const Text('x'),
          action: SnackBarAction(label: 'u', onPressed: () {}),
        );
        return const SizedBox();
      }),
    ));
    expect(bar.persist, isFalse,
        reason: 'a bar with an action persists by default; this one must not');
    expect(bar.duration, const Duration(seconds: 8));
  });

  testWidgets('an action toast leaves on its own, and outlasts four seconds',
      (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(PlayerPage));
    ScaffoldMessenger.of(ctx).showSnackBar(gxActionSnackBar(
      ctx,
      content: Text(tr('Tags reset to the file')),
      action: SnackBarAction(label: tr('Undo'), onPressed: () {}),
    ));
    await tester.pump();
    await pumpSeconds(tester, 5);
    expect(find.byType(SnackBar), findsOneWidget,
        reason: 'four seconds was too short to reach an undo');
    await pumpSeconds(tester, 6);
    expect(find.byType(SnackBar), findsNothing,
        reason: 'it must leave without being tapped');
  });

  testWidgets('a plain toast still leaves after four seconds', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(PlayerPage));
    ScaffoldMessenger.of(ctx)
        .showSnackBar(SnackBar(content: Text(tr('Copied the file name'))));
    await tester.pump();
    await pumpSeconds(tester, 6);
    expect(find.byType(SnackBar), findsNothing);
  });
}
