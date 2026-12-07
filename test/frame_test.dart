// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/drag_area.dart';
import 'package:gexoplayer/ui/player_page.dart';


/// The app's own frame, and the background that drags it.
///
/// No test here can see a window: whether the corners are round, whether a drag
/// snaps to the screen edge and whether the resize border is still there are
/// judgements for a person in front of Windows. What can be checked is the
/// decision about which frame to wear, the two ways back to the native bar, and
/// the thing that would make a background drag unusable - a control losing its
/// press to the drag underneath it.

void main() {
  tearDown(() => GxL10n.lang = GxLang.en);

  group('the frame', () {
    test('is the app\'s own on Windows and the system\'s everywhere else', () {
      expect(
        frameModeFor(nativeRequested: false, supported: true),
        GxFrameMode.custom,
      );
      expect(
        frameModeFor(nativeRequested: false, supported: false),
        GxFrameMode.native,
      );
      expect(frameSupportedOn('windows'), isTrue);
      expect(frameSupportedOn('linux'), isFalse);
      expect(frameSupportedOn('android'), isFalse);
    });

    test('the launch flag wins over the default, and changes nothing else', () {
      expect(nativeTitleBarFlag([gxNativeTitleBarFlag]), isTrue);
      expect(nativeTitleBarFlag(['song.mp3', gxNativeTitleBarFlag]), isTrue);
      expect(nativeTitleBarFlag(['song.mp3']), isFalse);
      expect(nativeTitleBarFlag(const []), isFalse);
      expect(
        frameModeFor(nativeRequested: true, supported: true),
        GxFrameMode.native,
      );
    });
  });

  group('the saved choice', () {
    test('survives a save and a load', () {
      final s = GxPlayerState()..nativeTitleBar = true;
      final back = GxPlayerState.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.nativeTitleBar, isTrue);
      // An older file has no such key, and the app's own frame is the default.
      expect(GxPlayerState.fromJson(const {}).nativeTitleBar, isFalse);
    });

    test('is read before the first frame, from the state file alone', () async {
      final dir = await Directory.systemTemp.createTemp('gx-frame');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/state.json');

      expect(await StateStore.savedNativeTitleBar(file: f), isFalse);

      await f.writeAsString(jsonEncode({'nativeTitleBar': true}));
      expect(await StateStore.savedNativeTitleBar(file: f), isTrue);

      await f.writeAsString(jsonEncode({'nativeTitleBar': false}));
      expect(await StateStore.savedNativeTitleBar(file: f), isFalse);

      // A file that cannot be read is not a reason to fail a launch.
      await f.writeAsString('not json');
      expect(await StateStore.savedNativeTitleBar(file: f), isFalse);
    });
  });

  group('the background that drags', () {
    /// A page with a control and a scrollable sitting on a draggable
    /// background, which is the arrangement that decides whether the drag
    /// swallows presses or not.
    Widget harness(FakeFramePort port, {int taps = 0, int scrolls = 0}) {
      return MaterialApp(
        home: Scaffold(
          body: GxDragArea(
            port: port,
            child: Column(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    key: const ValueKey('control'),
                    onPressed: () {},
                    icon: const Icon(Icons.play_arrow),
                  ),
                ),
                Expanded(
                  child: ListView(
                    key: const ValueKey('list'),
                    children: [
                      for (var i = 0; i < 40; i++)
                        SizedBox(height: 40, child: Text('row $i')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('an empty patch of background moves the window',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(harness(port));

      // Between the control and the list: background, and nothing on it.
      final rect = tester.getRect(find.byKey(const ValueKey('control')));
      final empty = Offset(rect.right + 40, rect.center.dy);
      final drag = await tester.startGesture(empty);
      await drag.moveBy(const Offset(60, 30));
      await tester.pump();
      await drag.up();
      await tester.pump();

      expect(port.calls, ['drag']);
    });

    testWidgets('a control on the background keeps its press, and does not drag',
        (tester) async {
      final port = FakeFramePort();
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GxDragArea(
              port: port,
              child: Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  key: const ValueKey('control'),
                  onPressed: () => taps++,
                  icon: const Icon(Icons.play_arrow),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('control')));
      await tester.pump();

      // The failure this guards is the one that reads as a dead button: the
      // drag underneath takes the press and the control never fires.
      expect(taps, 1);
      expect(port.calls, isEmpty);
    });

    testWidgets('a scrollable on the background scrolls instead of dragging',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(harness(port));

      final before = tester
          .widget<Scrollable>(
            find.descendant(
              of: find.byKey(const ValueKey('list')),
              matching: find.byType(Scrollable),
            ),
          )
          .controller!
          .offset;

      await tester.drag(find.byKey(const ValueKey('list')), const Offset(0, -120));
      await tester.pump();

      final after = tester
          .widget<Scrollable>(
            find.descendant(
              of: find.byKey(const ValueKey('list')),
              matching: find.byType(Scrollable),
            ),
          )
          .controller!
          .offset;
      expect(after, greaterThan(before));
      expect(port.calls, isEmpty);
    });

    testWidgets('the player gets the drag layer only with the app\'s own frame',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: FakeFramePort(),
            frameMode: GxFrameMode.custom,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('window-drag')), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(backend: FakeBackend(), persist: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('window-drag')), findsNothing);
    });
  });
}
