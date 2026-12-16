// The first run, with no library at all: what the app shows before he has
// picked a folder, in both languages.
//
// This is a visible thing, so the evidence is the frame, not a green gate.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';
import 'support/log_cleanup.dart';

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'];

  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('shots: first run, no library, ${lang.name}', (tester) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Nothing on disk: a library file that does not exist loads as an empty
      // library, which is the first run.
      final tmp = Directory.systemTemp.createTempSync('gxfirst');
      addTearDown(() => deleteTestDir(tmp));
      // The language is a setting, so a first run in Arabic is a first run whose
      // state says Arabic. The page reads it from the state and sets the
      // catalogue from it, which is why setting the catalogue alone did nothing.
      final stateFile = File(p.join(tmp.path, 'state.json'));
      stateFile.writeAsStringSync(
          jsonEncode((GxPlayerState()..lang = lang).toJson()));
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: key,
          child: PlayerPage(
            backend: FakeBackend(),
            persist: true,
            libraryStore:
                GxLibraryStore(() async => File(p.join(tmp.path, 'none.json'))),
            stateStore: StateStore(file: stateFile),
            // The tag file too: without it the page reaches for the real app
            // support directory, which a test cannot have, and the frame shows
            // a banner about tag edits a first run has never made.
            tagsFile: File(p.join(tmp.path, 'tags.json')),
          ),
        ),
      ));
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // ignore: avoid_print
      print('first run ${lang.name}: "Add files" reads "${tr('Add files')}"');
      await savePng(tester, key, p.join(dir!, 'first_run_empty_${lang.name}.png'));

      // And the library screen the empty state's button opens.
      final add = find.byKey(const ValueKey('empty-add'));
      if (add.evaluate().isNotEmpty) {
        await tester.tap(add);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await savePng(
            tester, key, p.join(dir, 'first_run_library_${lang.name}.png'));
      }
    }, skip: dir == null);
  }
}
