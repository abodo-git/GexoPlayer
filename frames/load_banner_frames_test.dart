// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/support.dart';

/// The banner he sees when the saved queue could not be read: the real
/// PlayerPage, in Arabic, at the widths a phone actually uses. A new piece of
/// chrome nobody has looked at is the one that overflows in RTL.
///
/// Two states, because they say different things: a restore that threw (no
/// file to name) and a file that existed but could not be read (the banner has
/// to name the file it kept, on one line at 280).
class _Broken extends StateStore {
  _Broken(File f) : super(file: f);
  @override
  Future<GxPlayerState> load() async =>
      throw const FileSystemException('the saved queue cannot be read');
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> shot(
    WidgetTester tester,
    double w,
    StateStore store, {
    required String name,
    bool realIo = false,
  }) async {
    GxL10n.lang = GxLang.ar;
    stubPathProvider();
    final tmp = Directory.systemTemp.createTempSync('gxbanner');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final libFile = File('${tmp.path}/library.json');
    final lib = GxLibrary()..favorites.add('/demo/blue_hour.mp3');
    libFile.writeAsStringSync('${lib.toJson()}');

    tester.view.physicalSize = Size(w, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: true,
            libraryStore: GxLibraryStore(() async => libFile),
            stateStore: store,
          ),
        ),
      ),
    );
    if (realIo) {
      // A file read is real IO and a chain of awaits: each needs a turn.
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull, reason: 'nothing overflowed');
    final banner = tester.getRect(find.byKey(const ValueKey('load-banner')));
    final retry = tester.getRect(find.byKey(const ValueKey('load-retry')));
    final fresh = tester.getRect(find.byKey(const ValueKey('load-start-fresh')));
    final screen = tester.getRect(find.byType(PlayerPage));
    final names = find.textContaining('.corrupt-');
    debugPrint(
      'FRAME banner $name w=${w.toInt()} banner=$banner retry=$retry '
      'fresh=$fresh screen=$screen '
      'inBounds=${retry.left >= 0 && fresh.right <= screen.right} '
      'asideLine=${names.evaluate().length}',
    );
    expect(banner.height, lessThan(screen.height * 0.35),
        reason: 'the banner leaves the queue usable');
    expect(retry.left, greaterThanOrEqualTo(screen.left));
    expect(fresh.right, lessThanOrEqualTo(screen.right));

    if (Platform.environment['SHOTS_DIR'] != null) {
      await savePng(
        tester,
        key,
        '${Platform.environment['SHOTS_DIR']}/$name.png',
      );
    }
  }

  for (final w in [320.0, 280.0]) {
    testWidgets('load banner, restore threw, at ${w.toInt()} wide', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('gxstate');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await shot(
        tester,
        w,
        _Broken(File('${tmp.path}/state.json')),
        name: 'load_banner_w${w.toInt()}',
      );
    });

    testWidgets('load banner, corrupt file named, at ${w.toInt()} wide', (
      tester,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('gxstate');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final file = File('${tmp.path}/state.json')
        ..writeAsStringSync('{"positionMs": 4242, "tracks": [ broken');
      await shot(
        tester,
        w,
        StateStore(file: file),
        name: 'load_banner_aside_w${w.toInt()}',
        realIo: true,
      );
    });
  }
}
