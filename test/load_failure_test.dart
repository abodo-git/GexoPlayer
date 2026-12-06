import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

// A saved file that cannot be read used to look exactly like no saved file:
// an empty queue, no explanation, and the next save overwriting the bytes.
// The page now says what happened, names the file it kept, and offers two ways
// out. These tests drive the page, because that is where he finds out.
class _ThrowingStore extends StateStore {
  _ThrowingStore(File f) : super(file: f);
  int loads = 0;
  @override
  Future<GxPlayerState> load() async {
    loads++;
    throw const FileSystemException('restore blew up');
  }
}

class _FlakyStore extends StateStore {
  _FlakyStore(File f) : super(file: f);
  int loads = 0;
  @override
  Future<GxPlayerState> load() async {
    loads++;
    if (loads == 1) throw const FileSystemException('first read fails');
    return super.load();
  }
}

void main() {
  late Directory tmp;
  late File stateFile;
  late File libFile;

  setUp(() {
    stubPathProvider();
    tmp = Directory.systemTemp.createTempSync('gxfail');
    stateFile = File('${tmp.path}/state.json');
    libFile = File('${tmp.path}/library.json');
    // A saved queue with something in it, and a healthy library.
    stateFile.writeAsStringSync(jsonEncode({'tracks': [], 'positionMs': 4242}));
    final lib = GxLibrary()..favorites.add('/demo/blue_hour.mp3');
    libFile.writeAsStringSync(jsonEncode(lib.toJson()));
  });
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  // Real file IO does not run under the test's fake clock: the store's load
  // only finishes inside runAsync, so the banner is asserted after that.
  Future<void> settleIo(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, StateStore store) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          libraryStore: GxLibraryStore(() async => libFile),
          stateStore: store,
        ),
      ),
    );
    await settleIo(tester);
  }

  testWidgets('a corrupt saved queue is kept aside and the banner names it', (
    tester,
  ) async {
    stateFile.writeAsStringSync('{"tracks": [ broken');
    final store = StateStore(file: stateFile);
    await pump(tester, store);

    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(find.text('Your saved data could not be read'), findsOneWidget);
    // The banner names the file he can be pointed at, not just "an error".
    expect(find.textContaining('.corrupt-'), findsOneWidget);
    final aside = store.asidePath;
    expect(aside, isNotNull);
    expect(File(aside!).readAsStringSync(), '{"tracks": [ broken',
        reason: 'the original bytes survive');
    expect(stateFile.existsSync(), isFalse, reason: 'nothing left to overwrite');
  });

  testWidgets('a restore that throws keeps the saved file and says so', (
    tester,
  ) async {
    final store = _ThrowingStore(stateFile);
    await pump(tester, store);

    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(store.open, isFalse, reason: 'the gate stays closed');
    expect(jsonDecode(stateFile.readAsStringSync())['positionMs'], 4242,
        reason: 'the saved queue was not touched');
  });

  testWidgets('edits made while the load failed go to a recovery file', (
    tester,
  ) async {
    final store = _ThrowingStore(stateFile);
    await pump(tester, store);
    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);

    // The page's own periodic save, then the debounce.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );

    final recovery = File('${stateFile.path}.recovery');
    debugPrint('RECOVERY exists=${recovery.existsSync()} '
        'live=${jsonDecode(stateFile.readAsStringSync())['positionMs']}');
    expect(recovery.existsSync(), isTrue, reason: 'the session is not lost');
    expect(jsonDecode(stateFile.readAsStringSync())['positionMs'], 4242,
        reason: 'and the saved queue still is not overwritten');
  });

  testWidgets('Retry opens the gate once the load succeeds', (tester) async {
    final store = _FlakyStore(stateFile);
    await pump(tester, store);
    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(store.open, isFalse);

    await tester.tap(find.byKey(const ValueKey('load-retry')));
    await settleIo(tester);

    expect(store.loads, greaterThanOrEqualTo(2));
    expect(store.open, isTrue, reason: 'released only because it worked');
    expect(find.byKey(const ValueKey('load-banner')), findsNothing);
  });

  testWidgets('Start fresh asks first, and only then starts writing', (
    tester,
  ) async {
    final store = _ThrowingStore(stateFile);
    await pump(tester, store);

    await tester.tap(find.byKey(const ValueKey('load-start-fresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('load-start-fresh-confirm')),
        findsOneWidget);

    // Cancel changes nothing: the banner and the closed gate stay.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(store.open, isFalse);

    await tester.tap(find.byKey(const ValueKey('load-start-fresh')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('load-start-fresh-confirm')));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );

    expect(find.byKey(const ValueKey('load-banner')), findsNothing);
    expect(store.open, isTrue, reason: 'the deliberate choice opens the gate');
    expect(jsonDecode(stateFile.readAsStringSync())['positionMs'], isNot(4242),
        reason: 'a fresh queue is written over the one he gave up on');
  });
}
