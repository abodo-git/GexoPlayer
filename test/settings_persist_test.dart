// A setting has to survive the screen, not just the file.
//
// The round-trip test proves the saved state comes back from a load. It cannot
// see the path between them: the control the user touched, the page field it
// set, the snapshot written 600 ms later, and the field the rebuilt page reads
// before its first frame. A value can be correct in the file and still revert
// on screen - a restore that never reaches the field, a snapshot that reads a
// stale copy, a control whose change never marks the state dirty.
//
// So this drives the real page: open the settings sheet, change a switch,
// leave, come back, and then restart the page against the same store and read
// the switch's own value off the rebuilt screen.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// An in-memory store that remembers what the page asked it to save. A widget
/// test's clock never runs a file read or write to completion, so the store is
/// the seam: it is where a restart begins.
class _RecordingState extends StateStore {
  _RecordingState([GxPlayerState? initial])
      : state = initial ?? GxPlayerState(),
        super(file: null);

  GxPlayerState state;
  int saves = 0;

  @override
  Future<GxPlayerState> load() async => state;

  @override
  Future<void> save(GxPlayerState s) async {
    state = s;
    saves++;
  }

  @override
  Future<void> saveRecovery(GxPlayerState s) async {
    state = s;
    saves++;
  }
}

class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary() : super(() async => throw StateError('unused in tests'));

  @override
  Future<GxLibrary> load() async => GxLibrary();
}

Future<void> _pumpPage(WidgetTester tester, StateStore store) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: true,
        stateStore: store,
        libraryStore: _MemoryLibrary(),
        initialTracks: demoTracks(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
}

/// The switch's own value, as the screen holds it - not the page field, not the
/// saved state.
bool _remainingSwitch(WidgetTester tester) {
  final f = find.descendant(
    of: find.byKey(const ValueKey('show-remaining')),
    matching: find.byType(Switch),
  );
  return tester.widget<Switch>(f).value;
}

Future<void> _closeSettings(WidgetTester tester) async {
  await tester.tapAt(const Offset(8, 8));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('a change made in the sheet is still there when it is reopened',
      (tester) async {
    await _pumpPage(tester, _RecordingState());

    await _openSettings(tester);
    expect(_remainingSwitch(tester), isFalse, reason: 'the default is off');
    await tester.tap(find.byKey(const ValueKey('show-remaining')));
    await tester.pumpAndSettle();
    expect(_remainingSwitch(tester), isTrue);

    await _closeSettings(tester);
    await _openSettings(tester);
    expect(
      _remainingSwitch(tester),
      isTrue,
      reason: 'leaving and returning to the sheet must not revert the change',
    );
  });

  testWidgets('the change reaches the store and comes back on a restart',
      (tester) async {
    final store = _RecordingState();
    await _pumpPage(tester, store);

    await _openSettings(tester);
    await tester.tap(find.byKey(const ValueKey('show-remaining')));
    await tester.pumpAndSettle();

    // The page saves on a 600 ms debounce; let it fire.
    await tester.pump(const Duration(milliseconds: 700));
    expect(store.saves, greaterThan(0),
        reason: 'changing a setting has to reach the store');
    expect(store.state.showRemaining, isTrue,
        reason: 'the saved snapshot has to carry the change');

    // Restart: a new page, the same store, nothing shared but the saved state.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpPage(tester, store);
    await _openSettings(tester);
    expect(
      _remainingSwitch(tester),
      isTrue,
      reason: 'a setting changed in the sheet has to be on screen after a '
          'restart, which is the only place the user can tell it survived',
    );
  });
}
