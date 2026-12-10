import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

// A saved file that cannot be read used to look exactly like no saved file:
// an empty queue, no explanation, and the next save overwriting the bytes.
// The page now says what happened, names the file it kept, and offers two ways
// out.
//
// The seam these tests sit on is the store's report (loadError/asidePath),
// not real file IO: a widget test's clock never runs a file read to
// completion, so a test that depends on one proves nothing about the page.
// The store's own behaviour with a real corrupt file is covered in
// write_gate_test.dart.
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
    return GxPlayerState()..positionMs = 4242;
  }
}

/// A file that existed but could not be read: what StateStore reports after
/// moving the bytes aside.
class _UnreadableStore extends StateStore {
  _UnreadableStore(File f) : live = f, super(file: f);
  final File live;
  @override
  Future<GxPlayerState> load() async {
    loadError = 'FormatException: unexpected end of input';
    asidePath = '${live.path}.corrupt-1796558510591862';
    return GxPlayerState();
  }
}

/// A library that loads without touching disk: the page's Retry awaits the
/// library store, and a real read never finishes under the test's clock.
class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary() : super(() async => throw StateError('unused in tests'));
  @override
  Future<GxLibrary> load() async =>
      GxLibrary()..favorites.add('/demo/blue_hour.mp3');
}

/// Records which door a write went through, so the gate's effect is visible
/// without touching disk.
class _RecordingStore extends StateStore {
  _RecordingStore(File f) : super(file: f);
  bool saved = false;
  bool recovered = false;
  @override
  Future<GxPlayerState> load() async =>
      throw const FileSystemException('restore blew up');
  @override
  Future<void> save(GxPlayerState s) async => saved = true;
  @override
  Future<void> saveRecovery(GxPlayerState s) async => recovered = true;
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

  Future<void> pump(WidgetTester tester, StateStore store) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: true,
          libraryStore: _MemoryLibrary(),
          stateStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an unreadable saved queue is explained and the kept file named',
      (tester) async {
    final store = _UnreadableStore(stateFile);
    await pump(tester, store);

    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(find.text('Your saved data could not be read'), findsOneWidget);
    // The banner names the file he can be pointed at, not just "an error":
    // the name is split so the milliseconds stay whole at any width.
    expect(find.byKey(const ValueKey('load-copy-aside')), findsOneWidget);
    expect(find.textContaining('state.json.corrupt'), findsOneWidget);
    expect(find.textContaining('-1796558510591862'), findsOneWidget);
    // The file was moved aside, so the live path is free for this session.
    expect(store.open, isTrue, reason: 'nothing left to protect');
  });

  testWidgets('the kept file name is copied to the clipboard, whole', (
    tester,
  ) async {
    // The clipboard is a platform channel: assert what the app actually hands
    // the platform, not the toast that follows it. A copy that silently does
    // nothing must not pass on a confirmation.
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final store = _UnreadableStore(stateFile);
    await pump(tester, store);
    await tester.tap(find.byKey(const ValueKey('load-copy-aside')));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['text'], store.asidePath,
        reason: 'the whole path, not the shortened label on screen');
    expect(find.text('Copied the file name'), findsOneWidget);
  });

  testWidgets('the log path is one tap away from the banner', (tester) async {
    // Someone looking at "your saved data could not be read" has one thing to
    // send us, and it is the log. The path is what the clipboard gets: the log
    // itself can be a quarter of a megabyte.
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final log = File('${tmp.path}/gexoplayer.log');
    GxAppLog.useForTesting(log);
    addTearDown(() => GxAppLog.file = null);

    await pump(tester, _UnreadableStore(stateFile));
    expect(find.byKey(const ValueKey('load-copy-log')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('load-copy-log')));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['text'], log.path);
    expect(find.text('Copied the log path'), findsOneWidget);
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
    final store = _RecordingStore(stateFile);
    await pump(tester, store);
    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);

    // The page's own periodic save, then the debounce.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));

    expect(store.recovered, isTrue, reason: 'the session went to recovery');
    expect(store.saved, isFalse, reason: 'and never over the saved queue');
  });

  testWidgets('Retry opens the gate once the load succeeds', (tester) async {
    final store = _FlakyStore(stateFile);
    await pump(tester, store);
    expect(find.byKey(const ValueKey('load-banner')), findsOneWidget);
    expect(store.open, isFalse);

    await tester.tap(find.byKey(const ValueKey('load-retry')));
    await tester.pumpAndSettle();

    expect(store.loads, greaterThanOrEqualTo(2));
    expect(store.open, isTrue, reason: 'released only because it worked');
    expect(find.byKey(const ValueKey('load-banner')), findsNothing);
  });

  testWidgets('Start fresh asks first, and only then writes over the old file',
      (tester) async {
    final store = _RecordingStore(stateFile);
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
    expect(store.saved, isFalse);

    await tester.tap(find.byKey(const ValueKey('load-start-fresh')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('load-start-fresh-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('load-banner')), findsNothing);
    expect(store.open, isTrue, reason: 'the deliberate choice opens the gate');
    expect(store.saved, isTrue, reason: 'a fresh queue is written, on purpose');
  });
}
