import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/window_size.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The window at the smallest size the app allows itself.
///
/// The app declares a floor of [gxMinWindow] and asks the window manager for it,
/// but nothing had ever measured the layout at that size. A floor that the app's
/// own layout does not fit is a promise the window manager keeps and the page
/// breaks: the person drags the corner in, and a control leaves the window.
///
/// The threshold, named before any number is read: at the floor, every
/// interactive control the page draws is fully inside the window, and the page
/// throws no overflow. The count fails at zero, because a loop over nothing
/// passes every assertion here.
///
/// The plant is in the file rather than in a commit: the same measurement below
/// the floor has to fail. Probed to find where the layout actually breaks, and
/// the answer was 260 by 380 and smaller - it still fits at 300 by 420 with no
/// control outside the window and no overflow. So the declared floor of 360 by
/// 480 sits 60 wide and 60 tall above the last size that fits, which is the
/// headroom this case now records rather than assumes.
///
/// Below the floor the page now loses content instead of overflowing: at 260x380
/// it still draws every control inside the window, and the queue body is not
/// drawn at all - the panel keeps its header and gives up the list. The plant
/// measures that, because it is what the floor is for.

/// Every interactive control drawn inside [window], with the ones that are not
/// fully inside it.
({int measured, List<String> outside}) measureControls(
  WidgetTester tester,
  Rect window,
) {
  final outside = <String>[];
  var measured = 0;
  for (final element in find
      .byWidgetPredicate((w) =>
          w is GxIconButton ||
          w is IconButton ||
          w is TextButton ||
          w is Slider ||
          w is Switch)
      .evaluate()) {
    final rect = tester.getRect(find.byWidget(element.widget));
    if (rect.isEmpty) continue;
    measured++;
    final name = element.widget is GxIconButton
        ? 'icon:${(element.widget as GxIconButton).tooltip}'
        : element.widget is TextButton
            ? 'text:${(element.widget as TextButton).child}'
            : element.widget.runtimeType.toString();
    if (rect.left < window.left - 0.5 ||
        rect.right > window.right + 0.5 ||
        rect.top < window.top - 0.5 ||
        rect.bottom > window.bottom + 0.5) {
      outside.add('$name at ${rect.left.toStringAsFixed(0)},'
          '${rect.top.toStringAsFixed(0)} '
          '${rect.width.toStringAsFixed(0)}x${rect.height.toStringAsFixed(0)}');
    }
  }
  return (measured: measured, outside: outside);
}

Future<void> pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: demoTracks(),
      frame: FakeFramePort(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('the page fits the floor it declares', (tester) async {
    GxL10n.lang = GxLang.en;
    await pumpAt(tester, gxMinWindow);
    final window = tester.getRect(find.byType(MaterialApp));
    // ignore: avoid_print
    print('floor ${gxMinWindow.width}x${gxMinWindow.height}: '
        'window ${window.width}x${window.height}');

    final m = measureControls(tester, window);
    // ignore: avoid_print
    print('floor: ${m.measured} controls measured, '
        '${m.outside.length} outside the window');

    expect(m.measured, greaterThan(0),
        reason: 'no interactive control was found at the floor, so this case '
            'measured nothing');
    expect(m.outside, isEmpty,
        reason: 'at the declared floor these controls are not inside the '
            'window: ${m.outside.join(", ")}');
    expect(tester.takeException(), isNull,
        reason: 'the page overflowed at its own declared floor');
    // The queue body is drawn at the floor and gone below it: that difference is
    // what makes the plant below measure the floor rather than nothing.
    expect(find.byKey(const ValueKey('queue-body')), findsOneWidget,
        reason: 'the queue body is not drawn at the declared floor');
  });

  testWidgets('the page fits the floor in Arabic too', (tester) async {
    // Arabic labels are not the same width as English ones, and the floor is a
    // number the window manager keeps whatever language the app is in.
    GxL10n.lang = GxLang.ar;
    await pumpAt(tester, gxMinWindow);
    final window = tester.getRect(find.byType(MaterialApp));
    final m = measureControls(tester, window);
    // ignore: avoid_print
    print('floor in Arabic: ${m.measured} controls measured, '
        '${m.outside.length} outside the window');

    expect(m.measured, greaterThan(0),
        reason: 'no interactive control was found at the floor in Arabic');
    expect(m.outside, isEmpty,
        reason: 'at the declared floor these controls are not inside the '
            'window in Arabic: ${m.outside.join(", ")}');
    expect(tester.takeException(), isNull,
        reason: 'the page overflowed at its own declared floor in Arabic');
  });

  testWidgets('below the floor the same measurement fails and names them',
      (tester) async {
    // The plant, kept in the file so the case above cannot go quiet. 260 by 380
    // is where the page stops fitting: probed at 340, 300, 260, 240 and 200
    // wide, it fits at 300 by 420 and throws at 260 by 380. If this ever
    // passes, the measurement above is not measuring.
    GxL10n.lang = GxLang.en;
    const below = Size(260, 380);
    await pumpAt(tester, below);
    final window = tester.getRect(find.byType(MaterialApp));
    final m = measureControls(tester, window);
    // ignore: avoid_print
    print('below the floor ${below.width}x${below.height}: '
        '${m.measured} measured, ${m.outside.length} outside: '
        '${m.outside.join(" | ")}');

    final threw = tester.takeException() != null;
    // What is lost below the floor changed when the queue panel learned to hold
    // whatever height it is handed: the page no longer overflows at 260x380, it
    // simply gives the queue no room at all, and the queue body - the list of
    // tracks - is not drawn. That is the thing the floor protects, so it is the
    // thing this plant measures now. Before that fix the same case failed on an
    // overflow of 22 pixels, and this plant caught the change rather than going
    // quiet, which is what it is for.
    final body = find.byKey(const ValueKey('queue-body'));
    final bodyHeight = body.evaluate().isEmpty ? 0.0 : tester.getRect(body).height;
    // ignore: avoid_print
    print('below the floor: queue body '
        '${body.evaluate().isEmpty ? "not drawn" : "${bodyHeight.toStringAsFixed(0)} tall"}');
    expect(m.outside.isNotEmpty || threw || bodyHeight < 1, isTrue,
        reason: 'at ${below.width.toInt()}x${below.height.toInt()} - below the '
            '${gxMinWindow.width.toInt()}x${gxMinWindow.height.toInt()} floor - '
            'nothing left the window, nothing overflowed and the queue body is '
            'still drawn, so the floor is not protecting anything measurable '
            'and the case above proves nothing');
  });
}
