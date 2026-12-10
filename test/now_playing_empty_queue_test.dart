import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// Up next with nothing in it at all.
///
/// The sheet had one empty state for two different situations: a track playing
/// with nothing after it, and no track at all. The second one said "Nothing
/// queued after this track" - a sentence about a track that does not exist -
/// and offered "Repeat the list", which would repeat nothing.
void main() {
  setUpAll(loadTestFonts);

  Future<void> openEmpty(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await pumpFresh(
      tester,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: NowPlayingPage(
          engine: engine,
          changes: ValueNotifier(0),
          position: ValueNotifier(Duration.zero),
          duration: ValueNotifier(Duration.zero),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
  }

  testWidgets('an empty queue says the queue is empty, not that a track has '
      'nothing after it', (tester) async {
    await openEmpty(tester);
    expect(find.text(tr('Nothing queued yet.')), findsOneWidget);
    expect(
      find.text(tr('Add a folder of audio files to fill it.')),
      findsOneWidget,
      reason: 'the way out is how to fill it, not how to repeat it',
    );
    expect(
      find.text(tr('Nothing queued after this track')),
      findsNothing,
      reason: 'there is no track for anything to be after',
    );
    expect(
      find.byKey(const ValueKey('np-repeat-all')),
      findsNothing,
      reason: 'offering to repeat an empty list repeats nothing',
    );
  });
}
