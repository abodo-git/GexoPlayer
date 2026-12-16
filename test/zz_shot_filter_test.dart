import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


Future<void> _shoot(
  WidgetTester tester, {
  required bool arabic,
  required String query,
  required String out,
}) async {
  await loadTestFonts(arabic: arabic);
  if (arabic) GxL10n.lang = GxLang.ar;
  addTearDown(() => GxL10n.lang = GxLang.en);
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final key = GlobalKey();
  GxTrack tk(String path, String title, String artist) => GxTrack(path, title)
    ..artist = artist
    ..duration = const Duration(minutes: 3, seconds: 20)
    ..metaLoaded = true;
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            tk('/0.mp3', 'أحمد', 'فاطمة'),
            tk('/1.mp3', 'Night Drive', 'Gexo Quartet'),
            tk('/2.mp3', 'مصطفى', 'فاطمة'),
            tk('/3.mp3', 'Amber', 'Gexo Quartet'),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byTooltip(tr('Search (Ctrl+F)')));
  await tester.pump();
  await tester.enterText(find.byType(TextField), query);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await savePng(tester, key, out);
}

void main() {
  testWidgets('shot: filter hides the playing track, english', (tester) async {
    // "أحمد" is playing and does not match, so the notice is up.
    await _shoot(
      tester,
      arabic: false,
      query: 'gexo',
      out: '/tmp/shots/filter_hidden.png',
    );
  });
}
