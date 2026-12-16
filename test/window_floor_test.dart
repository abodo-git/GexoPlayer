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
/// There is no below-the-floor case any more. The window manager holds the app to
/// the floor the app declares, so a smaller window cannot occur, and a case at one
/// would assert a state that cannot happen. The floor's failure is carried by the
/// arithmetic in test/queue_header_test.dart instead: given the body height, the
/// row height and the scale, the queue keeps its row plus margin and the strip is
/// what gives way.
///
/// The floor case carries the other half of the same statement: every region is
/// drawn, non-empty and inside the window there - the title, the seek row, the
/// queue header, the queue body and the first queue row. Five regions at the
/// floor in both languages, none missing.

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

/// The regions the page draws at the floor, by a finder that names each one, with
/// what is missing, empty or off the window.
///
/// A floor that only keeps controls inside the window can still be a floor where
/// a whole region quietly disappears - the queue body did exactly that below the
/// floor. This is the other half: at the floor every region is drawn and reachable.
({int checked, List<String> missing}) measureRegions(
  WidgetTester tester,
  Rect window,
) {
  final missing = <String>[];
  final regions = <String, Finder>{
    'now playing title': find.byType(Text).first,
    'seek row': find.byType(Slider),
    'queue header': find.byKey(const ValueKey('queue-total')),
    'queue body': find.byKey(const ValueKey('queue-body')),
    'queue first row': find.descendant(
      of: find.byKey(const ValueKey('queue-body')),
      matching: find.byType(ListTile),
    ),
  };
  var checked = 0;
  regions.forEach((name, finder) {
    if (finder.evaluate().isEmpty) {
      missing.add('$name not drawn');
      return;
    }
    final r = tester.getRect(finder.first);
    checked++;
    if (r.height < 1 || r.width < 1) {
      missing.add('$name is ${r.width.toStringAsFixed(0)}x'
          '${r.height.toStringAsFixed(0)}');
    } else if (r.top < window.top - 0.5 ||
        r.bottom > window.bottom + 0.5 ||
        r.left < window.left - 0.5 ||
        r.right > window.right + 0.5) {
      missing.add('$name at ${r.left.toStringAsFixed(0)},'
          '${r.top.toStringAsFixed(0)} '
          '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)} '
          'is off the window');
    }
  });
  return (checked: checked, missing: missing);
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
    // Every region, not only every control: a floor where a whole region quietly
    // disappears is not a floor. The queue body is drawn here and gone below it,
    // which is what makes the plant below measure the floor rather than nothing.
    final regions = measureRegions(tester, window);
    // ignore: avoid_print
    print('floor regions: ${regions.checked} drawn and inside, '
        '${regions.missing.length} missing');
    expect(regions.checked, greaterThan(0),
        reason: 'no region was found at the floor, so this case measured nothing');
    expect(regions.missing, isEmpty,
        reason: 'at the declared floor these regions are missing or out of '
            'place: ${regions.missing.join("; ")}');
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
    final regions = measureRegions(tester, window);
    // ignore: avoid_print
    print('floor regions in Arabic: ${regions.checked} drawn and inside, '
        '${regions.missing.length} missing');
    expect(regions.missing, isEmpty,
        reason: 'at the declared floor in Arabic these regions are missing or '
            'out of place: ${regions.missing.join("; ")}');
  });

  // The below-floor case used to live here: a window smaller than the floor,
  // where the page was supposed to lose content rather than break. The window
  // manager holds the app to gxMinWindow - the app asks for it - so a case at
  // 260x380 or 220x300 asserts a state that cannot happen, and a plant that
  // cannot fire is worse than no plant. The failure moved to the arithmetic that
  // decides what the queue gets, in test/queue_header_test.dart, where a body one
  // pixel short of a row is a number rather than a window: that can fail, and it
  // fails for the reason this file is about. The cases above stay as the
  // statement of the good state.
}
