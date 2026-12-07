// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/state_store.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/caption_bar.dart';
import 'package:gexoplayer/ui/theme.dart';

/// The app's own title bar, and the frame it sits on.
///
/// No test here can see a window: whether the caption looks right, whether a
/// drag snaps to the screen edge and whether the resize border is still there
/// are all judgements for a person in front of Windows. What can be checked is
/// every decision the caption makes - which buttons exist, where they sit,
/// what each one asks the window for, and that a press on a button is not a
/// drag - plus the two ways back to the native bar.

final GxPalette _palette = paletteFor(GxThemeMode.modern);

Widget _harness(
  FakeFramePort port, {
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  home: Directionality(
    textDirection: direction,
    child: Scaffold(
      body: Column(
        children: [
          GxCaptionBar(port: port, palette: _palette),
          const Expanded(child: SizedBox()),
        ],
      ),
    ),
  ),
);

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

  group('the caption buttons', () {
    test('are minimise, maximise, close - in that order', () {
      expect(gxCaptionButtons(resizable: true), [
        GxCaptionButton.minimize,
        GxCaptionButton.maximizeRestore,
        GxCaptionButton.close,
      ]);
    });

    test('lose the middle one when the window cannot be resized', () {
      expect(gxCaptionButtons(resizable: false), [
        GxCaptionButton.minimize,
        GxCaptionButton.close,
      ]);
    });

    test('name the middle one for what it will do next', () {
      expect(captionTooltip(GxCaptionButton.maximizeRestore, maximized: false),
          'Maximise');
      expect(captionTooltip(GxCaptionButton.maximizeRestore, maximized: true),
          'Restore');
      GxL10n.lang = GxLang.ar;
      expect(captionTooltip(GxCaptionButton.maximizeRestore, maximized: false),
          'تكبير');
      expect(captionTooltip(GxCaptionButton.maximizeRestore, maximized: true),
          'استعادة');
      expect(captionTooltip(GxCaptionButton.close, maximized: false), 'إغلاق');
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

    test('is read before the first frame, from the state file alone',
        () async {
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

  group('the caption bar', () {
    testWidgets('is one 32px strip', (tester) async {
      await tester.pumpWidget(_harness(FakeFramePort()));
      expect(
        tester.getSize(find.byKey(const ValueKey('caption-bar'))).height,
        gxCaptionHeight,
      );
    });

    testWidgets('puts the buttons at the right edge, in both directions',
        (tester) async {
      for (final dir in [TextDirection.ltr, TextDirection.rtl]) {
        final port = FakeFramePort();
        await tester.pumpWidget(_harness(port, direction: dir));
        final bar = tester.getRect(find.byKey(const ValueKey('caption-bar')));
        final close = tester.getRect(find.byKey(const ValueKey('caption-close')));
        final max = tester.getRect(
          find.byKey(const ValueKey('caption-maximizeRestore')),
        );
        final min = tester.getRect(find.byKey(const ValueKey('caption-minimize')));
        // Windows chrome does not mirror with the text: close is against the
        // right edge and minimise is to its left, in an Arabic window too.
        expect(close.right, moreOrLessEquals(bar.right));
        expect(close.left, moreOrLessEquals(max.right));
        expect(max.left, moreOrLessEquals(min.right));
        expect(min.left, greaterThan(bar.left));
      }
    });

    testWidgets('each button asks the window for its own thing, and never drags',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(_harness(port));

      await tester.tap(find.byKey(const ValueKey('caption-minimize')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('caption-maximizeRestore')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('caption-close')));
      await tester.pump();

      expect(port.calls, ['minimize', 'toggleMaximize', 'close']);
      // A press on a button must not start a window move: that is the failure
      // that makes a custom frame feel broken.
      expect(port.calls, isNot(contains('drag')));
    });

    testWidgets('the empty strip drags the window, and a double click maximises',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(_harness(port));

      final strip = tester.getCenter(find.byKey(const ValueKey('caption-drag')));
      // Well clear of the buttons, which start at the right edge.
      final empty = Offset(strip.dx - 250, strip.dy);

      final drag = await tester.startGesture(empty);
      await drag.moveBy(const Offset(-40, 20));
      await tester.pump();
      await drag.up();
      await tester.pump();
      expect(port.calls, ['drag']);

      await tester.tapAt(empty);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tapAt(empty);
      // Past the double-tap window, so the recognizer's timer does not outlive
      // the test.
      await tester.pump(const Duration(milliseconds: 400));
      expect(port.calls, ['drag', 'toggleMaximize']);
    });

    testWidgets('follows the window when something else maximises it',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(_harness(port));

      expect(find.byIcon(Icons.crop_square), findsOneWidget);
      expect(find.byIcon(Icons.filter_none), findsNothing);

      // Dragged to the top of the screen, or maximised by the system: the
      // button has to say what it will do next, not what it last did.
      port.setMaximized(true);
      await tester.pump();
      expect(find.byIcon(Icons.filter_none), findsOneWidget);
      expect(find.byIcon(Icons.crop_square), findsNothing);
    });

    testWidgets('drops the maximise button on a window that cannot resize',
        (tester) async {
      final port = FakeFramePort()..resizable = false;
      await tester.pumpWidget(_harness(port));
      expect(find.byKey(const ValueKey('caption-minimize')), findsOneWidget);
      expect(find.byKey(const ValueKey('caption-close')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('caption-maximizeRestore')),
        findsNothing,
      );
    });

    testWidgets('close goes red under the pointer, and the others do not',
        (tester) async {
      final port = FakeFramePort();
      await tester.pumpWidget(_harness(port));

      Color? colourOf(String key) => tester
          .widget<Container>(
            find
                .descendant(
                  of: find.byKey(ValueKey('caption-$key')),
                  matching: find.byType(Container),
                )
                .first,
          )
          .color;

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('caption-close'))),
      );
      await tester.pump();
      expect(colourOf('close'), const Color(0xFFC42B1C));

      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('caption-minimize'))),
      );
      await tester.pump();
      expect(colourOf('minimize'), isNot(const Color(0xFFC42B1C)));
      expect(colourOf('minimize'), isNot(Colors.transparent));

      // Off the bar: the fill goes away again.
      await mouse.moveTo(const Offset(4, 300));
      await tester.pump(const Duration(seconds: 2));
      expect(colourOf('minimize'), Colors.transparent);
      expect(colourOf('close'), Colors.transparent);
    });
  });
}
