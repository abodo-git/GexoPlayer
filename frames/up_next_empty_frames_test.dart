import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// The up-next sheet with nothing in it, at phone size. A sheet is a drawing
/// question: whether it hugs its content, whether the empty state is centred,
/// and whether the sentence reads as something a person would say.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('FRAME up next, empty queue, ${lang.name}', (tester) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final engine = AudioEngine(
        backend: FakeBackend(),
        onChanged: () {},
        checkFiles: false,
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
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
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('np-up-next')));
      await tester.pumpAndSettle();
      final sheet = tester.getRect(find.text(tr('Nothing queued yet.')));
      debugPrint(
        'FRAME up-next-empty @${lang.name}: sheetText=${sheet.width.toStringAsFixed(1)}'
        'x${sheet.height.toStringAsFixed(1)} top=${sheet.top.toStringAsFixed(1)}',
      );
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/up_next_empty_${lang.name}.png');
      }
    });
  }
}
