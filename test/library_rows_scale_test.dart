// Fifty thousand rows: what the list builds for the first paint, and for one
// scroll.
//
// The library screen is a lazy list, and lazy is the whole claim. A list that
// builds every row it knows about turns a big library into a long first frame
// and a scroll that cannot keep up; a lazy one builds the window on screen plus
// the cache extent around it, whatever the library's size.
//
// The instrument is a count, not a clock: how many row widgets exist after the
// first paint, and how many after a scroll. The clock is printed beside it as a
// reading, because a timing assertion on a shared runner goes red on a slow day
// and green on a regression that lands on a fast one.
//
// The count is proved against the library itself: row 49,999 is not on screen,
// so a list that built the library would show it and a lazy one cannot.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';
import 'package:path/path.dart' as p;

import 'support.dart';

const int _n = 50000;

/// A library of [_n] entries, built in memory: the model half of this size is
/// measured in test/scale_probe_test.dart, and what is under test here is what
/// the list does with it.
GxLibrary _build() {
  final lib = GxLibrary();
  for (var i = 0; i < _n; i++) {
    final title = 'Track ${i.toString().padLeft(5, '0')}';
    final path = p.join('/music', 'Artist ${i % 97}', 'Album ${i % 13}',
        '$title.mp3');
    lib.entries[path] = GxEntry(
      path,
      title,
      artist: 'Artist ${i % 97}',
      album: 'Album ${i % 13}',
      durationMs: 180000 + i,
    );
  }
  return lib;
}

Future<void> _open(WidgetTester tester, GxLibrary lib) async {
  tester.view.physicalSize = const Size(420, 820);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: LibraryPage(
      library: lib,
      palette: modernPalette,
      onChanged: () {},
      onPlay: (t, s) async {},
      onAdd: (t) async {},
      onPlayNext: (t) async {},
      onScan: () async => null,
    ),
  ));
}

/// How many row widgets the entries list has built. A row is one [LayoutBuilder]
/// in this page's list; the count is read from the widgets that exist, so a
/// builder that ran for every entry would show up here as [_n].
int _builtRows(WidgetTester tester) =>
    tester.widgetList<LayoutBuilder>(find.byType(LayoutBuilder)).length;

void main() {
  setUpAll(loadTestFonts);

  testWidgets('fifty thousand rows: the first paint builds the window, not the '
      'library', (tester) async {
    final lib = _build();
    expect(lib.entries.length, _n, reason: 'the fixture has to be the library');

    // The surface with fifty thousand rows on it is a search that matches the
    // whole library: the tabs group by album, artist, genre and folder, and the
    // rows appear under one of those or under a query.
    final sw = Stopwatch()..start();
    await _open(tester, lib);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'track');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final firstPaintMs = sw.elapsedMilliseconds;

    final rows = _builtRows(tester);
    // ignore: avoid_print
    print('rows: $_n entries, first paint built $rows rows, '
        '${firstPaintMs}ms for the frame');

    expect(rows, greaterThan(0),
        reason: 'the count has to see the rows it is counting');
    expect(rows, lessThan(200),
        reason: 'the first paint built $rows rows for a $_n entry library: a '
            'list that builds the library is the cost this is here to stop');
    expect(find.text('Track 00000'), findsOneWidget,
        reason: 'the first row is on screen, so the count is looking at the '
            'real list');
    expect(find.text('Track 49999'), findsNothing,
        reason: 'the last row is not on screen, so a list that built the '
            'library would be showing it');

    // The next keystroke is the same list with the fold already paid: the
    // difference between the two readings is the fold, and the second one is
    // what the person feels while typing.
    final sw2 = Stopwatch()..start();
    await tester.enterText(find.byType(TextField).first, 'trac');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // ignore: avoid_print
    print('rows: the next keystroke took ${sw2.elapsedMilliseconds}ms for the '
        'frame, ${_builtRows(tester)} rows built');

    // One scroll, the way a person moves: a drag, then the frames after it.
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pump();
    final afterRows = _builtRows(tester);
    // ignore: avoid_print
    print('rows: after one scroll of 3000 px, $afterRows rows built');

    expect(afterRows, lessThan(200),
        reason: 'the scroll built $afterRows rows: it is rebuilding the '
            'library instead of moving a window over it');
    expect(find.text('Track 00000'), findsNothing,
        reason: 'the first row has scrolled off and has to be gone');
  });
}
