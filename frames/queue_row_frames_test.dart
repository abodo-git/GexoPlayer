import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/support.dart';

/// The queue list's own missing row, drawn.
///
/// The up-next sheet's row was wrong in a way only a frame showed: a Latin name
/// and an Arabic marker in one Text resolve their own order and one strike runs
/// through both. The queue list builds the same line, and "the row is wider so
/// it has more room" is not an argument - width has nothing to do with bidi.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  testWidgets('queue row, missing file, mixed script', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final tracks = demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    );
    tracks[1].missing = true;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: tracks,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    debugPrint('QUEUEROW missing=${tracks[1].missing} exception=${tester.takeException()}');
    if (dir.isNotEmpty) {
      await savePng(tester, key, '$dir/queue_missing_ar.png');
    }
  });
}
