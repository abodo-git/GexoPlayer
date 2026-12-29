import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/launch_args.dart';
import 'package:gexoplayer/core/second_launch.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/tray.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'support/log_cleanup.dart';

/// A second launch, from the message to the window.
///
/// What he reported: he opens the app while it is already running and hidden in
/// the tray, and nothing happens at all, as if the program were not responding.
/// The second process found the first and exited - and then called
/// SetForegroundWindow on a window that was hidden rather than minimised, which
/// does nothing anyone can see.
///
/// Two halves, and only one of them can be run here. The Windows half posts a
/// message at a window and cannot be executed on this machine at all; the Dart
/// half is what the message lands on, and that is what this file pins: the two
/// ends agree on the name they talk over, and an arriving message puts the
/// window back on screen whether it was hidden to the tray, down in the taskbar,
/// or on screen behind something else.

const _codec = StandardMethodCodec();

/// Deliver a platform call the way the runner's InvokeMethod does.
Future<void> _fromWindows(String method) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    GxSecondLaunch.channelName,
    _codec.encodeMethodCall(MethodCall(method)),
    (_) {},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the runner and the app talk over the same name', () {
    // A channel whose two ends disagree does nothing and says nothing, which is
    // the exact shape of the bug being fixed. The strings are written twice, in
    // two languages, so this reads the runner's own source rather than trusting
    // that they still match.
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();
    final main = File('windows/runner/main.cpp').readAsStringSync();
    final header = File('windows/runner/flutter_window.h').readAsStringSync();

    expect(runner, contains('"${GxSecondLaunch.channelName}"'),
        reason: 'the runner does not open a channel named '
            '${GxSecondLaunch.channelName}');
    expect(runner, contains('"${GxSecondLaunch.method}"'),
        reason: 'the runner does not invoke ${GxSecondLaunch.method}');
    // The message the second launch posts is the one the window handles, and
    // both take it from the same constant rather than each writing a number.
    expect(main, contains('kGexoActivateMessage'),
        reason: 'the second launch does not post the activation message');
    expect(runner, contains('kGexoActivateMessage'),
        reason: 'the window does not handle the activation message');
    expect(header, contains('kGexoActivateMessage ='));
    // A hidden window is not iconic, which is what the old branch got wrong, so
    // the launch that finds one has to make it visible and not only foreground.
    expect(main, contains('IsWindowVisible'),
        reason: 'a hidden window would be left invisible');
    expect(main, contains('PostMessageW'));
  });

  test('a hidden window is shown, focused, and the menu says so', () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    expect(window.visible, isFalse);
    expect(tray.lastActions.last, GxTrayAction.quit,
        reason: 'the menu should be offering Show window, not Hide to tray');

    GxL10n.lang = GxLang.en;
    await c.reveal();

    expect(window.shows, 1, reason: 'the window was not shown');
    expect(window.focuses, 1, reason: 'the window was not brought to the front');
    expect(window.visible, isTrue);
    // The tray line follows the window: it now offers to hide again rather than
    // to show a window that is already there.
    final line = tray.lastMenu
        .firstWhere((i) => i.action == GxTrayAction.showHide);
    expect(line.label, tr('Hide to tray'));
  });

  test('a window down in the taskbar is restored, not just shown', () async {
    // show() makes a hidden window visible and leaves a minimised one
    // minimised, so the two states need two different calls. This is the case
    // the old code half-handled and the one a person hits after clicking the
    // taskbar button instead of the tray icon.
    final tray = FakeTrayIcon();
    final window = FakeWindowPort()..minimized = true;
    final c = GxTrayController(tray: tray, window: window);
    await c.start();

    await c.reveal();

    expect(window.restores, 1, reason: 'the minimised window was not restored');
    expect(window.shows, 0,
        reason: 'showing a minimised window leaves it minimised');
    expect(window.minimized, isFalse);
    expect(window.focuses, 1);
  });

  test('a window already on screen is brought forward and nothing else',
      () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();

    await c.reveal();

    expect(window.shows, 0);
    expect(window.restores, 0);
    expect(window.focuses, 1, reason: 'it was left behind another window');
  });

  test('the message from Windows reaches the window', () async {
    // End to end through the channel: the call the runner sends, delivered as
    // the platform delivers it, with the real handler registered by
    // GxSecondLaunch.listen.
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    GxSecondLaunch.listen(() => c.reveal());

    await _fromWindows(GxSecondLaunch.method);
    await Future<void>.delayed(Duration.zero);

    expect(window.shows, 1,
        reason: 'the second launch reached the channel and nothing moved');
    expect(window.visible, isTrue);
  });

  test('--start-hidden is the flag the runner reads, and it opens hidden',
      () async {
    // The tray case is the one he reported, and the only way to reach it from
    // outside the app is to have the app put itself there. The flag is read in
    // both places - Dart decides the app's own state, the runner decides
    // whether the first frame shows the window - so the two literals have to
    // stay the same one.
    final flagHeader =
        File('windows/runner/start_hidden_flag.h').readAsStringSync();
    final runner = File('windows/runner/flutter_window.cpp').readAsStringSync();

    expect(startHiddenFlag([gxStartHiddenFlag]), isTrue);
    expect(startHiddenFlag(['song.mp3']), isFalse);
    // The two languages have to agree on the string, and the runner's half of
    // it lives in the header that the C++ test compiles.
    expect(flagHeader, contains('"$gxStartHiddenFlag"'),
        reason: 'the runner does not read $gxStartHiddenFlag');
    expect(runner, contains('start_hidden_'),
        reason: 'the first frame would show a window that asked to stay hidden');

    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();

    expect(window.visible, isFalse);
    final line =
        tray.lastMenu.firstWhere((i) => i.action == GxTrayAction.showHide);
    expect(line.label, tr('Show window'),
        reason: 'the tray has to offer the way back into a hidden window');
  });

  testWidgets('the flag is written down where a person can find it', (
    tester,
  ) async {
    // A feature nobody can find is a feature for the person who wrote it. The
    // row sits in the same settings sheet as the log path, and it names the
    // flag itself so the shortcut can be edited without reading the source.
    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          frame: FakeFramePort(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();

    // The row that used to name the flag is a switch now: a person asked to
    // add --start-hidden to a shortcut by hand is being handed the source
    // rather than a setting, and he said so.
    final row = find.byKey(const ValueKey('start-in-tray'));
    expect(row, findsOneWidget,
        reason: 'nothing in the app opens straight to the tray');
    expect(find.textContaining(gxStartHiddenFlag), findsNothing,
        reason: 'the settings sheet still tells a person to edit a shortcut');
    expect(tester.widget<SwitchListTile>(row).value, isFalse,
        reason: 'the app opens in front of the person until they say so');
  });

  test('the flag is parsed by a function, before the vector is moved', () {
    // The defect this guards, in one line: the first version searched for the
    // flag in a vector that `std::move` had already emptied, so it was never
    // found and nothing in the program said so. The parse is now a function,
    // and the order it is called in is checked here rather than remembered.
    final main = File('windows/runner/main.cpp').readAsStringSync();
    final header =
        File('windows/runner/start_hidden_flag.h').readAsStringSync();

    final parse = main.indexOf('HasStartHiddenFlag(command_line_arguments)');
    final move = main.indexOf('std::move(command_line_arguments)');
    expect(parse, greaterThanOrEqualTo(0),
        reason: 'the runner does not use the start-hidden parse function');
    expect(move, greaterThanOrEqualTo(0),
        reason: 'the entrypoint arguments are no longer moved - check this test');
    expect(parse, lessThan(move),
        reason: 'the flag is read after the move, so it reads an empty vector: '
            'that is the exact defect this guards against');
    expect(header, contains('inline bool HasStartHiddenFlag('),
        reason: 'the parse is not a function in its own header, so it cannot '
            'be compiled and run without Windows');
  });

  test('the parse answers correctly, compiled and run here', () {
    // The one piece of the runner that does not need Windows, so it is checked
    // on every machine that runs this suite instead of only on the runner.
    final probe = Process.runSync(
      'sh',
      ['-c', 'command -v g++ || command -v clang++'],
    );
    final compiler = (probe.stdout as String).trim();
    expect(compiler, isNotEmpty,
        reason: 'no C++ compiler here, so the start-hidden parse is unproven on '
            'this machine - install one rather than skipping this');

    final dir = Directory.systemTemp.createTempSync('gx_flag');
    addTearDown(() => deleteTestDir(dir));
    final exe = p.join(dir.path, 'start_hidden_flag_test');
    // Run the compiler through the shell that found it. On Windows `command -v`
    // answers with a POSIX path like /c/mingw64/bin/g++, which the process
    // launcher cannot execute; the shell that printed it can.
    final build = Process.runSync('sh', [
      '-c',
      r'"$0" -std=c++17 -I windows/runner '
          r'tool/win/start_hidden_flag_test.cpp -o "$1"',
      compiler,
      exe,
    ]);
    expect(build.exitCode, 0,
        reason: 'the parse test did not compile:\n${build.stderr}');
    final run = Process.runSync('sh', ['-c', r'"$0"', exe]);
    expect(run.exitCode, 0,
        reason: 'the parse answered wrongly:\n${run.stdout}');
    expect(run.stdout as String, contains('all start-hidden parse answers'),
        reason: 'the test ran but did not report its answers');
  });

  test('another method on the channel is not a launch', () async {
    final tray = FakeTrayIcon();
    final window = FakeWindowPort();
    final c = GxTrayController(tray: tray, window: window);
    await c.start();
    await c.hideToTray();
    GxSecondLaunch.listen(() => c.reveal());

    await _fromWindows('somethingElse');
    await Future<void>.delayed(Duration.zero);

    expect(window.shows, 0);
    expect(window.visible, isFalse);
  });
}
