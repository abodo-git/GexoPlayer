import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The mini player at a large text setting.
///
/// The mini player sizes itself from its own layout - it asks the window for the
/// height the layout needs - and that was measured at the default text size. A
/// larger setting makes the same layout taller, so the question is whether the
/// fit still holds: the window it asks for has to be a window every control fits
/// in, not a window that fitted the smaller text.
///
/// Threshold, named first: at 2x, every interactive control the mini player
/// draws is fully inside the window it asked for, nothing overflows, and the
/// count is above zero. The 1x case runs first as the plant: if 1x already
/// fails, the measurement is wrong and not the app.
Future<double> pumpMini(WidgetTester tester, {required double scale}) async {
  tester.view.physicalSize = const Size(760, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final frame = FakeFramePort();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(760, 600),
        textScaler: TextScaler.linear(scale),
      ),
      child: PlayerPage(
        backend: FakeBackend(),
        frame: frame,
        persist: false,
        initialTracks: demoTracks(
          cover: File('test/fixtures/cover.png').readAsBytesSync(),
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('mini-toggle')));
  await tester.pumpAndSettle();
  final sizes = frame.calls.where((c) => c.startsWith('size:')).toList();
  expect(sizes, isNotEmpty,
      reason: 'mini asked for no size at all, so there is nothing to fit');
  final height = double.parse(sizes.last.split('x').last);
  tester.view.physicalSize = Size(760, height);
  await tester.pumpAndSettle();
  return height;
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final scale in [1.0, 2.0]) {
    testWidgets('the mini player holds at ${scale}x', (tester) async {
      GxL10n.lang = GxLang.en;
      final height = await pumpMini(tester, scale: scale);
      final window = tester.getRect(find.byType(MaterialApp));
      var measured = 0;
      final outside = <String>[];
      for (final element in find
          .byWidgetPredicate((w) =>
              w is GxIconButton || w is IconButton || w is Slider)
          .evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        if (rect.isEmpty) continue;
        measured++;
        final name = element.widget is GxIconButton
            ? 'icon:${(element.widget as GxIconButton).tooltip}'
            : element.widget.runtimeType.toString();
        if (rect.left < window.left - 0.5 ||
            rect.right > window.right + 0.5 ||
            rect.top < window.top - 0.5 ||
            rect.bottom > window.bottom + 0.5) {
          outside.add('$name at ${rect.top.toStringAsFixed(0)}');
        }
      }
      // ignore: avoid_print
      print('mini ${scale}x: height ${height.toStringAsFixed(0)}, '
          '$measured controls, ${outside.length} outside');

      expect(measured, greaterThan(0),
          reason: 'the mini player drew no interactive control at ${scale}x');
      expect(outside, isEmpty,
          reason: 'at ${scale}x these mini controls are outside the window it '
              'asked for: ${outside.join(", ")}');
      expect(tester.takeException(), isNull,
          reason: 'the mini player overflowed at ${scale}x');
    });
  }
}
