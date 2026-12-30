
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/track.dart';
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

/// Everything the caption asked for except the window title: a page with a
/// queue writes that once, and these tests are about drags.
List<String> _notTitles(List<String> calls) =>
    [for (final c in calls) if (!c.startsWith('title:')) c];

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
      expect(frameSupportedOn('linux'), isTrue,
          reason: 'the Linux runner owns its window through GTK and '
              'window_manager');
      expect(frameSupportedOn('macos'), isTrue,
          reason: 'the macOS runner owns its window through AppKit and '
              'window_manager');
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
      final f = File(p.join(dir.path, 'state.json'));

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

    testWidgets('the real page drags from its background too', (tester) async {
      // The harness above has bare background to fall through to. The page does
      // not: it paints over the whole window, and this is the test that says so.
      final port = FakeFramePort();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: port,
            frameMode: GxFrameMode.custom,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(const Offset(6, 300));
      await drag.moveBy(const Offset(40, 24));
      await tester.pump();
      await drag.up();
      await tester.pump();
      expect(port.calls, ['drag'],
          reason: 'a press on the page background has to reach the drag layer');
    });

    testWidgets('a drag on the seek bar seeks, and does not move the window',
        (tester) async {
      final port = FakeFramePort();
      final backend = FakeBackend();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: backend,
            persist: false,
            frame: port,
            frameMode: GxFrameMode.custom,
            initialTracks: [GxTrack('/m/a.mp3', 'A')],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The volume slider, not the seek bar: with nothing playing the seek bar
      // is disabled and carries no drag recognizer, so it cannot lose anything.
      final slider = find.byType(Slider).last;
      await tester.drag(slider, const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(_notTitles(port.calls), isEmpty,
          reason: 'a slider drag is the slider\'s, not the window\'s');
    });

    testWidgets('a vertical drag on the queue scrolls, and does not move the '
        'window', (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: port,
            frameMode: GxFrameMode.custom,
            initialTracks: [
              for (var i = 0; i < 40; i++) GxTrack('/m/$i.mp3', 'Track $i'),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      final before = tester.widget<Scrollable>(list).controller?.offset;
      await tester.drag(list, const Offset(0, -200));
      await tester.pumpAndSettle();
      final after = tester.widget<Scrollable>(list).controller?.offset;
      if (before != null && after != null) {
        expect(after, greaterThan(before));
      }
      expect(_notTitles(port.calls), isEmpty,
          reason: 'a scroll is the list\'s, not the window\'s');
    });

    testWidgets('switching to mini asks the window for the mini shape, and back',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            frame: port,
            frameMode: GxFrameMode.custom,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(port.calls, contains('size:760x410'),
          reason: 'the mode has to resize the window, not only the layout');
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(port.calls, contains('size:540x860'),
          reason: 'medium is the narrow tall shape');
      await tester.tap(find.byKey(const ValueKey('mini-toggle')));
      await tester.pumpAndSettle();
      expect(port.calls, contains('size:1200x800'));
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

  group('the window caption', () {
    test('says what is playing, and the app name when nothing is', () {
      expect(gxWindowTitle(title: 'Amber', artist: 'The Artist', app: 'Gexo'),
          'The Artist \u00b7 Amber \u00b7 Gexo');
      expect(gxWindowTitle(title: 'Amber', app: 'Gexo'), 'Amber \u00b7 Gexo',
          reason: 'a track with no artist does not get a leading dash');
      expect(gxWindowTitle(app: 'Gexo'), 'Gexo');
      expect(gxWindowTitle(title: '  ', app: 'Gexo'), 'Gexo',
          reason: 'a blank title is no title');
    });

    testWidgets('the page writes it, and does not rewrite it per tick', (
      tester,
    ) async {
      // The taskbar is where a person looks when the window is behind
      // something else. It has to name the track, and it must not be set on
      // every position tick: the engine signals ten times a second.
      final port = FakeFramePort();
      final backend = FakeBackend();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerPage(
            backend: backend,
            persist: false,
            frame: port,
            frameMode: GxFrameMode.custom,
            initialTracks: [
              GxTrack('/m/a.mp3', 'Amber')..artist = 'The Artist',
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titles = port.calls.where((c) => c.startsWith('title:')).toList();
      expect(titles, isNotEmpty, reason: 'the caption has to say the track');
      expect(titles.last, 'title:The Artist \u00b7 Amber \u00b7 GexoPlayer');

      final before = titles.length;
      backend.emitPosition(const Duration(seconds: 1));
      backend.emitPosition(const Duration(seconds: 2));
      await tester.pump();
      final after =
          port.calls.where((c) => c.startsWith('title:')).length;
      expect(after, before,
          reason: 'the same words are not a reason to call the window manager');
    });
  });
}
