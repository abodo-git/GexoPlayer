import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's tab strip at a large text setting and at the floor.
///
/// Seven tabs in a strip that scrolls, with a chevron for the reader who does not
/// know it moves. At 2x the tab labels are twice as wide, so on a 420 window the
/// last tabs sit past the edge - and a tab nobody can reach is a tab nobody has.
///
/// Threshold, named first: at each case the strip is inside the window, the
/// chevron is inside the window, all seven tabs are drawn, and pressing the
/// chevron brings the last tab fully inside the strip.
GxLibrary stripLib() {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title, album: 'Tone Poems')
      ..durationMs = 200000;
  }
  return l;
}

Future<void> openLibrary(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: stripLib(),
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  const tabs = ['Albums', 'Artists', 'Genres', 'Folders', 'Favorites', 'Recent', 'Playlists'];

  for (final c in [
    (const Size(420, 820), 1.0),
    (const Size(420, 820), 2.0),
    (const Size(420, 600), 2.0),
  ]) {
    testWidgets('the tab strip reaches its last tab at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openLibrary(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(LibraryPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      final strip = tester.getRect(find.byType(TabBar));
      final chevron = find.byTooltip(tr('More tabs'));
      // ignore: avoid_print
      print('tabs ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'strip ${strip.left.toStringAsFixed(0)}..${strip.right.toStringAsFixed(0)} '
          'of ${c.$1.width.toInt()}, chevron ${chevron.evaluate().length}');

      expect(chevron, findsOneWidget,
          reason: 'the strip has no chevron, so a tab past the edge has no way '
              'to be reached but a drag nobody knows about');
      final chevronRect = tester.getRect(chevron);
      expect(chevronRect.right, lessThanOrEqualTo(window.right + 0.5),
          reason: 'the chevron runs ${chevronRect.right - window.right} px off '
              'the window at ${c.$2}x');
      expect(chevronRect.left, greaterThanOrEqualTo(window.left - 0.5),
          reason: 'the chevron starts off the left of the window');

      for (final t in tabs) {
        expect(find.text(t), findsWidgets,
            reason: 'the $t tab is not in the strip at all');
      }

      // Press the chevron until the last tab is fully inside the strip, or give
      // up after enough presses to cover the whole strip.
      final lastTab = find.text('Playlists').first;
      var presses = 0;
      for (; presses < 8; presses++) {
        final r = tester.getRect(lastTab);
        if (r.left >= strip.left - 0.5 && r.right <= strip.right + 0.5) break;
        await tester.tap(chevron);
        await tester.pumpAndSettle();
      }
      final r = tester.getRect(lastTab);
      // ignore: avoid_print
      print('after $presses presses: last tab '
          '${r.left.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)} in a strip '
          '${strip.left.toStringAsFixed(0)}..${strip.right.toStringAsFixed(0)}');
      expect(r.left, greaterThanOrEqualTo(strip.left - 0.5),
          reason: 'the last tab still starts ${strip.left - r.left} px before the '
              'strip after $presses presses at ${c.$2}x');
      expect(r.right, lessThanOrEqualTo(strip.right + 0.5),
          reason: 'the last tab still runs ${r.right - strip.right} px past the '
              'strip after $presses presses at ${c.$2}x');
      expect(tester.takeException(), isNull,
          reason: 'the tab strip overflowed at ${c.$2}x text');
    });
  }
}
