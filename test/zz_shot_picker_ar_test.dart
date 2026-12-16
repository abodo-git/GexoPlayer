import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/playlist_picker.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  testWidgets('playlist picker in Arabic', (tester) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = Size(420 * shotDpr, 820 * shotDpr);
    tester.view.devicePixelRatio = shotDpr;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    lib.createPlaylist(
      'قائمة الصباح',
      paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
      id: 'p1',
    );
    lib.createPlaylist(
      'قائمة السفر',
      paths: const ['/demo/blue_hour.mp3'],
      id: 'p2',
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: modernPalette.material(),
          home: Scaffold(
            backgroundColor: modernPalette.windowBg,
            body: Builder(
              builder: (ctx) => Center(
                child: TextButton(
                  onPressed: () => GxPlaylistPicker.show(
                    ctx,
                    library: lib,
                    paths: const ['/demo/amber.flac'],
                    palette: modernPalette,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir!, 'picker_ar.png'));
    await tester.tap(find.byKey(const ValueKey('pick-new')));
    await tester.pumpAndSettle();
    await savePng(tester, key, p.join(dir, 'picker_new_ar.png'));
  }, skip: dir == null);
}
