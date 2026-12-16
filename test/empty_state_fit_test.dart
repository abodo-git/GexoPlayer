import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's empty state at a large text setting and at the floor.
///
/// An empty state is an icon, a title, a sentence and a button, centred in
/// whatever height it is given and scrollable when that height is not enough.
/// At 2x on a short window the four together are taller than the space, so what
/// matters is that the button - the one thing a person can act on - is reachable
/// and that nothing overflows.
///
/// Threshold, named first: at each case the title, the sentence and the button
/// are horizontally inside the window, a drag to the end leaves the button inside
/// it, nothing overflows, and the state drew its button at all.
///
/// The reach step is a guard at these sizes and the plant says so: replacing the
/// state's scroll with a plain centred box changes nothing here, because at 420
/// wide the icon, the title, the sentence and the button together fit in 600 even
/// at 2x - measured button 419..467 in a 600 tall window. What makes the scroll
/// live is a container shorter than its content, which is the up-next sheet's
/// empty state (137 tall) rather than a window; that is where the next case
/// belongs.
Future<void> openEmpty(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: GxLibrary(),
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
        onScan: () async => null,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0),
    (const Size(420, 820), 2.0),
    (const Size(420, 600), 2.0),
  ]) {
    testWidgets('the empty state fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openEmpty(tester, c.$1, c.$2);

      final window = Offset.zero & c.$1;
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(LibraryPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final button = find.byKey(const ValueKey('empty-scan'));
      final title = find.text(tr('Library is empty.'));
      final message = find.text(tr('Add a folder of audio files to fill it.'));
      expect(button, findsOneWidget,
          reason: 'the empty state drew no button, so there is nothing to act '
              'on');
      // ignore: avoid_print
      print('empty ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'title ${tester.getRect(title).top.toStringAsFixed(0)}, '
          'button ${tester.getRect(button).top.toStringAsFixed(0)}..'
          '${tester.getRect(button).bottom.toStringAsFixed(0)} of '
          '${c.$1.height.toInt()}');

      for (final f in [title, message]) {
        final r = tester.getRect(f);
        expect(r.left, greaterThanOrEqualTo(window.left - 0.5),
            reason: 'a line of the empty state starts off the left of the '
                'window');
        expect(r.right, lessThanOrEqualTo(window.right + 0.5),
            reason: 'a line of the empty state runs ${r.right - window.right} px '
                'off the right of the window at ${c.$2}x');
      }

      // The button is the one thing a person can act on: drag the state to its
      // end and it has to be inside the window.
      for (var i = 0; i < 4; i++) {
        final scrollable = find.byType(Scrollable);
        if (scrollable.evaluate().isEmpty) break;
        await tester.drag(scrollable.first, const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      final b = tester.getRect(button);
      // ignore: avoid_print
      print('after the drag: button ${b.top.toStringAsFixed(0)}..'
          '${b.bottom.toStringAsFixed(0)} in a window ending at '
          '${c.$1.height.toInt()}');
      expect(b.left, greaterThanOrEqualTo(window.left - 0.5),
          reason: 'the button starts off the left of the window');
      expect(b.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the button runs ${b.right - window.right} px off the right of '
              'the window at ${c.$2}x');
      expect(b.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the button is ${window.top - b.top} px above the window');
      expect(b.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the button is still ${b.bottom - window.bottom} px below the '
              'window after dragging the state to its end');
      expect(tester.takeException(), isNull,
          reason: 'the empty state overflowed at ${c.$2}x text');
    });
  }
}
