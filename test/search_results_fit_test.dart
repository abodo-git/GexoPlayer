import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's search results at a large text setting and at the floor.
///
/// Searching replaces the whole body with a result list under the app bar's
/// field. At 2x the rows are twice as tall and the field is twice as tall, so the
/// list has less room than it had at 1x - and the last of twenty results is what
/// a short window strands.
///
/// Threshold, named first: at each case the search field is inside the window,
/// the result list's viewport is inside the window, every row is horizontally
/// inside it, a fixed run of drags brings the last result inside, nothing
/// overflows, and the search found every track.
GxLibrary searchLib() {
  final l = GxLibrary();
  for (var i = 1; i <= 20; i++) {
    final n = i.toString().padLeft(2, '0');
    l.entries['/m/a/$n.mp3'] = GxEntry('/m/a/$n.mp3', 'Song $n',
        artist: 'Gexo Quartet', album: 'Tone Poems', trackNumber: i)
      ..durationMs = 180000;
  }
  return l;
}

Future<void> search(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: searchLib(),
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('lib-search')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'song');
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
    testWidgets('the search results fit at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await search(tester, c.$1, c.$2);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(LibraryPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never arrived: $arrived for a 10px unit');

      final window = Offset.zero & c.$1;
      final field = tester.getRect(find.byType(TextField).first);
      final list = tester.getRect(find.byType(ListView).first);
      final rows = find.byType(ListTile);
      // ignore: avoid_print
      print('search ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'field ${field.top.toStringAsFixed(0)}..'
          '${field.bottom.toStringAsFixed(0)}, list '
          '${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)} of '
          '${c.$1.height.toInt()}, ${rows.evaluate().length} rows');

      expect(rows, findsWidgets, reason: 'the search found nothing to measure');
      expect(field.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the search field starts above the window');
      expect(field.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the search field ends ${field.bottom - window.bottom} px '
              'below the window');
      expect(list.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the result list starts above the window');
      expect(list.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the result list ends ${list.bottom - window.bottom} px below '
              'the window, so its rows are clipped and cannot be scrolled to');

      for (final e in rows.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(window.left - 0.5),
            reason: 'a result row starts off the left of the window');
        expect(r.right, lessThanOrEqualTo(window.right + 0.5),
            reason: 'a result row runs ${r.right - window.right} px off the '
                'right of the window at ${c.$2}x');
      }

      // The twentieth result is what a short window strands. A fixed run of
      // drags, then measure: a list builds a row as soon as part of it is
      // visible.
      final last = find.text('Song 20');
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(last, findsOneWidget,
          reason: 'the last result never came into the list at ${c.$2}x: the '
              'list cannot be scrolled to it');
      final end = tester.getRect(last);
      // ignore: avoid_print
      print('after the drag: last result ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a window ending at '
          '${c.$1.height.toInt()}');
      expect(end.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the last result is ${window.top - end.top} px above the '
              'window');
      expect(end.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the last result is still ${end.bottom - window.bottom} px '
              'below the window after dragging the list to its end');
      expect(tester.takeException(), isNull,
          reason: 'the search results overflowed at ${c.$2}x text');
    });
  }
}
