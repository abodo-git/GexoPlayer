// A setting has to survive the screen, not just the file.
//
// The round-trip test proves the saved state comes back from a load. It cannot
// see the path between them: the control the user touched, the page field it
// set, the snapshot written 600 ms later, and the field the rebuilt page reads
// before its first frame. A value can be correct in the file and still revert
// on screen - a restore that never reaches the field, a snapshot that reads a
// stale copy, a control whose change never marks the state dirty.
//
// Three things that cost time to find, written here so the next person does
// not pay for them again.
//
// 1. The theme picker is NOT in the settings sheet. It lives in its own
//    Appearance sheet, reached from the more_vert menu (or the palette button,
//    which the compact layout hides). Tapping theme-* after opening Settings
//    finds nothing, and the failure reads as a missing key rather than as the
//    wrong sheet.
// 2. The equalizer is also its own sheet (more_vert -> Equalizer), and the
//    page behind it has sliders of its own - the seek bar and the volume. Scope
//    any slider finder to the sheet, or the count is wrong for a reason that
//    has nothing to do with the equalizer.
// 3. With persist on, the page loads tag edits through path_provider, which
//    has no implementation in a widget test and throws MissingPluginException.
//    Inject tagsFile (the seam that exists for this) so the plugin is never
//    reached.
//
// What this file drives, each asserted on the screen after leaving and
// returning to the sheet and again after a restart: the show-remaining switch,
// the language chip, the theme picker (asserted as pixels - the chosen theme's
// own window colour on screen, the previous one gone), and the equalizer
// (asserted as the slider values the screen draws, bands and preamp).
//
// What it does not drive: the other switches. Those are covered only by key coverage in state_roundtrip_test.dart,
// which proves a value is saved and read back - not that the screen shows it.
// Do not read this file as claiming more than it proves.
//
// So this drives the real page: open the settings sheet, change a switch,
// leave, come back, and then restart the page against the same store and read
// the switch's own value off the rebuilt screen.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/app_log.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/equalizer.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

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

/// A store whose writes do not land: the state file is on a full disk, or a
/// folder that was moved. The shipped store rethrows a settings write that
/// fails, and the page is what turns that into a sentence - so a fake that
/// always succeeds could not test the sentence at all.
class _FailingState extends _RecordingState {
  _FailingState([super.initial]);

  @override
  Future<void> save(GxPlayerState s) async {
    saves++;
    throw const FileSystemException('no space left on device');
  }
}

class _MemoryLibrary extends GxLibraryStore {
  _MemoryLibrary() : super(() async => throw StateError('unused in tests'));

  @override
  Future<GxLibrary> load() async => GxLibrary();
}

Future<void> _pumpPage(
  WidgetTester tester,
  StateStore store, {
  bool tracks = true,
  GlobalKey? shotKey,
}) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: shotKey,
        child: PlayerPage(
        backend: FakeBackend(),
        persist: true,
        stateStore: store,
        libraryStore: _MemoryLibrary(),
          initialTracks: tracks ? demoTracks() : null,
          // Injected so the page never reaches the path_provider plugin: a
          // missing file reads as no tag edits, which is what these tests want.
          tagsFile: File('/tmp/gx-settings-persist-no-such-file.json'),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _openEq(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Equalizer')));
  await tester.pumpAndSettle();
}

/// The preamp gain as the screen draws it: the first slider in the sheet.
double _drawnPreamp(WidgetTester tester) => tester
    .widgetList<Slider>(find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Slider),
    ))
    .first
    .value;

/// The band gains as the screen draws them: the slider's own value, which is
/// what sets the thumb position. Index 0 is the preamp, 1.. are the bands.
List<double> _drawnBands(WidgetTester tester) {
  // Scoped to the sheet: the page behind it has its own sliders (seek,
  // volume), and counting those would make the length check lie.
  final sliders = tester
      .widgetList<Slider>(find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Slider),
      ))
      .toList();
  expect(sliders.length, GxEq.bandFreqs.length + 1,
      reason: 'expected the preamp and one slider per band');
  return [for (final s in sliders.skip(1)) s.value];
}

Future<void> _openAppearance(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Appearance')));
  await tester.pumpAndSettle();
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
  const emptyEn = 'Nothing queued yet.';
  const emptyAr = 'لا شيء في قائمة الانتظار بعد.';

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

  testWidgets('the replay gain switch is off, and the choice survives', (
    tester,
  ) async {
    // The feature was withdrawn once for doing nothing while every test
    // passed. It comes back off, with a switch a person has to find, and the
    // choice is saved like every other setting - the switch on screen after a
    // restart is the only place anyone can tell it survived.
    final store = _RecordingState();
    await _pumpPage(tester, store);
    await _openSettings(tester);
    final sw = find.byKey(const ValueKey('replay-gain'));
    expect(sw, findsOneWidget, reason: 'the switch has to be reachable');
    expect(tester.widget<SwitchListTile>(sw).value, isFalse,
        reason: 'off until it is measured on a device');

    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(sw).value, isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    expect(store.state.replayGain, isTrue,
        reason: 'the choice has to reach the saved state');

    // Restart: a new page, the same store.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpPage(tester, store);
    await _openSettings(tester);
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('replay-gain')))
          .value,
      isTrue,
      reason: 'a setting the person turned on comes back on',
    );
  });

  testWidgets('the language chip changes the screen, and a restart restores it',
      (tester) async {
    // GxL10n.lang is a global the snapshot reads, so the chip can set the
    // global and the save can follow while the screen keeps the old language.
    // The assertion is therefore a string the screen renders, in both
    // languages, never the global itself.
    final store = _RecordingState();
    await _pumpPage(tester, store, tracks: false);
    expect(find.text(emptyEn), findsOneWidget);

    await _openSettings(tester);
    await tester.tap(find.byKey(const ValueKey('lang-ar')));
    await tester.pumpAndSettle();
    await _closeSettings(tester);
    await tester.pumpAndSettle();

    expect(
      find.text(emptyEn),
      findsNothing,
      reason: 'the screen kept the old language after the chip was tapped',
    );
    expect(find.text(emptyAr), findsOneWidget,
        reason: 'the screen has to follow the chip, not just the global');

    await tester.pump(const Duration(milliseconds: 700));
    expect(store.state.lang, GxLang.ar,
        reason: 'the language has to reach the store');

    // A restart is a new process, and this is the guard for the direction of
    // the language value: the page writes its snapshot on dispose, so the
    // snapshot has to read what the user chose from the page, never from the
    // process-wide GxL10n.lang. Resetting the global to the default BEFORE the
    // teardown is what proves it - a snapshot that reads the global saves
    // English over the Arabic choice here, and the restart assertion below
    // fails. Today the only writer of the global is this page, which is why
    // the defect was invisible; the second writer is the one that would have
    // found it in the wild.
    GxL10n.lang = GxLang.en;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(
      store.state.lang,
      GxLang.ar,
      reason: 'the page saved the ambient global instead of the language the '
          'user chose',
    );
    await _pumpPage(tester, store, tracks: false);
    expect(
      find.text(emptyAr),
      findsOneWidget,
      reason: 'the saved language has to be on screen after a restart',
    );
  });

  testWidgets('the theme picker repaints the screen, and a restart keeps it',
      (tester) async {
    // A theme is pixels, so this asserts pixels. The page is wrapped in a
    // RepaintBoundary and photographed before and after the picker is used:
    // the new theme's own window colour has to appear, the old one has to go,
    // and the shot has to have found the background at all - otherwise a
    // green here would only mean the probe looked nowhere.
    final shotKey = GlobalKey();
    final store = _RecordingState();
    await _pumpPage(tester, store, tracks: false, shotKey: shotKey);

    final modern = paletteFor(GxThemeMode.modern).windowBg;
    final ocean = paletteFor(GxThemeMode.ocean).windowBg;
    expect(modern, isNot(ocean), reason: 'the two themes must differ, or this '
        'test cannot tell them apart');

    final before = await _shot(tester, shotKey);
    expect(_count(before, modern), greaterThan(0),
        reason: 'the probe found none of the modern window colour on screen, '
            'so it is not measuring the theme');
    expect(_count(before, ocean), 0);

    await _openAppearance(tester);
    await tester.tap(find.byKey(const ValueKey('theme-ocean')));
    await tester.pumpAndSettle();
    await _closeSettings(tester);
    await tester.pumpAndSettle();

    final after = await _shot(tester, shotKey);
    expect(_count(after, ocean), greaterThan(0),
        reason: 'the screen is not painted in the chosen theme');
    expect(_count(after, modern), 0,
        reason: 'the old theme is still on screen');

    await tester.pump(const Duration(milliseconds: 700));
    expect(store.state.theme, GxThemeMode.ocean,
        reason: 'the theme has to reach the store');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpPage(tester, store, tracks: false, shotKey: shotKey);
    final restarted = await _shot(tester, shotKey);
    expect(_count(restarted, ocean), greaterThan(0),
        reason: 'the saved theme has to be on screen after a restart');
  });

  testWidgets('the equalizer is drawn, kept across the sheet, and restored',
      (tester) async {
    // A band gain is a number, so the assertion is the number the screen
    // draws - the slider's own value, which is its thumb position - not the
    // engine's field and not the store.
    final rock = GxEq.presets['Rock']!;
    final store = _RecordingState();
    await _pumpPage(tester, store, tracks: false);

    await _openEq(tester);
    expect(_drawnBands(tester), everyElement(0.0),
        reason: 'the equalizer starts flat');
    await tester.tap(find.widgetWithText(ActionChip, tr('Rock')));
    await tester.pumpAndSettle();
    expect(_drawnBands(tester), rock,
        reason: 'the drawn bands have to follow the preset');

    // The preamp is the same control with its own value, and it is the one the
    // presets do not touch, so it is driven directly: drag the slider and hold
    // the screen to whatever it drew, rather than to a number this test
    // predicts. A slider drag landing on a guessed value would be a test of
    // arithmetic, not of the control.
    await tester.drag(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Slider),
      ).first,
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    final preamp = _drawnPreamp(tester);
    expect(preamp, isNot(0.0), reason: 'the drag has to move the preamp');
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(preamp.toStringAsFixed(0)),
      ),
      findsWidgets,
      reason: 'the printed gain has to match the drawn value',
    );

    await _closeSettings(tester);
    await _openEq(tester);
    expect(_drawnBands(tester), rock,
        reason: 'closing and reopening the sheet must not lose the bands');
    expect(_drawnPreamp(tester), preamp,
        reason: 'closing and reopening the sheet must not lose the preamp');
    await _closeSettings(tester);

    await tester.pump(const Duration(milliseconds: 700));
    expect(store.state.eq.bands, rock,
        reason: 'the bands have to reach the store');
    expect(store.state.eq.preampDb, preamp,
        reason: 'the preamp has to reach the store');

    // Restart. This is the direction that matters: the equalizer is saved and
    // the rebuilt page has to load it back into the engine the sheet reads.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpPage(tester, store, tracks: false);
    await _openEq(tester);
    expect(_drawnBands(tester), rock,
        reason: 'the saved equalizer has to be drawn after a restart');
    expect(_drawnPreamp(tester), preamp,
        reason: 'the saved preamp has to be drawn after a restart');
  });

  test('a recovery write that does not land reaches the log', () async {
    // The recovery file only exists for the case where the live file could not
    // be read, so the session is the only copy. It used to say so with a
    // debugPrint, which a shipped Windows build writes to nowhere.
    final dir = Directory.systemTemp.createTempSync('gxrec');
    addTearDown(() => deleteTestDir(dir));
    final log = File(p.join(dir.path, 'gexoplayer.log'));
    GxAppLog.useForTesting(log);
    addTearDown(() => GxAppLog.file = null);

    // A file where the folder should be: the parent is not a directory, so the
    // write cannot land however deep the path goes.
    File(p.join(dir.path, 'gone')).writeAsStringSync('not a folder');
    final state = StateStore(file: File(p.join(dir.path, 'gone', 'state.json')));
    await state.saveRecovery(GxPlayerState());
    final lib = GxLibraryStore(
      () async => File(p.join(dir.path, 'gone', 'gexoplayer_library.json')),
    );
    await lib.saveRecovery(GxLibrary());
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final text = log.readAsStringSync();
    expect(text, contains('RECOVERY state not written'),
        reason: 'the settings copy is memory only, and the log says so');
    expect(text, contains('RECOVERY library not written'),
        reason: 'the edits are memory only, and the log says so');
  });

  test('a settings write that cannot land rejects instead of swallowing',
      () async {
    // The store used to catch and drop this: the call site could not tell a
    // save that landed from one that did not, which is how settings reverted on
    // the next launch with nothing said. The rejection is what the page turns
    // into a sentence. The queue file beside it writes fine, so the failure
    // here is the settings file's own.
    final dir = Directory.systemTemp.createTempSync('gxstate');
    addTearDown(() => deleteTestDir(dir));
    Directory(p.join(dir.path, 'state.json')).createSync();
    final store = StateStore(file: File(p.join(dir.path, 'state.json')));
    final s = GxPlayerState()..volume = 55;
    await expectLater(store.save(s), throwsA(isA<FileSystemException>()));
  });

  testWidgets('a settings save that does not land says so, once', (
    tester,
  ) async {
    // The person's volume, speed and EQ are on screen; the file that would
    // bring them back is not. Saying it once is the point: a notice on every
    // debounce is the same as none.
    final store = _FailingState(GxPlayerState());
    await _pumpPage(tester, store);
    await _openSettings(tester);
    await tester.tap(find.byKey(const ValueKey('show-remaining')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.saves, greaterThan(0), reason: 'the write was attempted');
    expect(
      find.text(tr('Your settings could not be saved')),
      findsOneWidget,
      reason: 'a save that did not land is not allowed to be silent',
    );
    // The next debounce does not say it again.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(tr('Your settings could not be saved')), findsOneWidget);
  });
}

/// The page as pixels, one image pixel per logical pixel.
Future<ByteData> _shot(WidgetTester tester, GlobalKey key) async {
  late ByteData data;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage();
    data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  });
  return data;
}

/// How many pixels are exactly this colour. Exact is right here: these are
/// flat background fills, not antialiased edges.
int _count(ByteData d, Color c) {
  final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
  var n = 0;
  for (var i = 0; i + 3 < d.lengthInBytes; i += 4) {
    if (d.getUint8(i) == r && d.getUint8(i + 1) == g && d.getUint8(i + 2) == b) {
      n++;
    }
  }
  return n;

}
