import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The queue used to have no controller at all: the playing row was marked, but
/// a track change left the listener looking at rows that had stopped playing.
void main() {
  setUpAll(loadTestFonts);

  final cover = File('test/fixtures/cover.png').readAsBytesSync();

  GxTrack tk(String path, String title) => GxTrack(path, title)
    ..duration = const Duration(seconds: 60)
    ..metaLoaded = true;

  Future<void> pumpPlayer(
    WidgetTester tester, {
    int tracks = 40,
    Map<int, Uint8List> covers = const {},
    Size size = const Size(420, 820),
    double scale = 1.0,
    GxLang? lang,
  }) async {
    // Only when a case asks: the Arabic cases below set the language themselves
    // and a default here would overwrite it.
    if (lang != null) GxL10n.lang = lang;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: [
            for (var i = 0; i < tracks; i++)
              tk('/m/$i.mp3', 'Track ${i + 1}')..cover = covers[i],
          ],
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> next(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      // Through the catalogue, not the English string: the Arabic cases below
      // ask the same question of a translated label.
      await tester.tap(find.byTooltip(tr('Next')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Rect queueRect(WidgetTester tester) =>
      tester.getRect(find.byType(ReorderableListView));

  /// The queue row for a title, not the big title on the now-playing display.
  Finder queueRow(String title) => find.descendant(
    of: find.byType(ReorderableListView),
    matching: find.text(title),
  );

  testWidgets('the scroll math and a rendered row agree on the pitch', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final first = tester.getRect(queueRow('Track 1'));
    final second = tester.getRect(queueRow('Track 2'));
    // _queueRowHeight in player_page is the number this pitch has to stay at.
    // 44, not 40: the row carries a 44 floor so a thumb can hit it.
    expect(second.top - first.top, closeTo(44, 0.5));
  });

  testWidgets('the cursor marking costs no layout, so the pitch holds', (
    tester,
  ) async {
    await pumpPlayer(tester);
    // Row one carries the cursor and row two does not. The marking has to be
    // painted over the row, not inset into it: a border on a Container pads the
    // row by the border width, and that pixel per row breaks the fixed pitch
    // the reveal math is written against.
    Rect row(String title) => tester.getRect(
      find
          .ancestor(of: queueRow(title), matching: find.byType(ListTile))
          .first,
    );
    expect(row('Track 1').height, closeTo(row('Track 2').height, 0.01));
    expect(row('Track 1').width, closeTo(row('Track 2').width, 0.01));
  });

  testWidgets('a track change far down the queue brings its row into view', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final list = queueRect(tester);
    expect(queueRow('Track 31'), findsNothing);
    await next(tester, 30);
    final r = tester.getRect(queueRow('Track 31'));
    expect(r.top, greaterThanOrEqualTo(list.top));
    expect(r.bottom, lessThanOrEqualTo(list.bottom));
    // And the row it started on is gone from the viewport.
    expect(queueRow('Track 1'), findsNothing);
  });

  testWidgets('a row that is already visible is left where it is', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final before = tester.getRect(queueRow('Track 1'));
    await next(tester, 2);
    // No scroll: the playing row moved down two rows inside the same viewport.
    expect(tester.getRect(queueRow('Track 1')), before);
    expect(queueRow('Track 3'), findsOneWidget);
  });

  testWidgets('a manual scroll suspends the reveal, then it resumes', (
    tester,
  ) async {
    await pumpPlayer(tester);
    // The user scrolls the queue himself.
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -120));
    await tester.pump();
    // Tracks change while he is looking at something else.
    await next(tester, 20);
    expect(queueRow('Track 21'), findsNothing);
    // Hands off for a few seconds and it lands on the playing row.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final list = queueRect(tester);
    final r = tester.getRect(queueRow('Track 21'));
    expect(r.top, greaterThanOrEqualTo(list.top));
    expect(r.bottom, lessThanOrEqualTo(list.bottom));
  });

  testWidgets('the playing row says so in the number slot', (tester) async {
    await pumpPlayer(tester);
    final list = find.byType(ReorderableListView);
    expect(
      find.descendant(of: list, matching: find.byIcon(Icons.play_arrow)),
      findsOneWidget,
    );
    // Row one carries the glyph instead of its number.
    expect(find.descendant(of: list, matching: find.text('1.')), findsNothing);
    await next(tester, 1);
    expect(
      find.descendant(of: list, matching: find.text('1.')),
      findsOneWidget,
    );
    expect(find.descendant(of: list, matching: find.text('2.')), findsNothing);
  });

  testWidgets('the reveal lands the row in the middle of the panel', (
    tester,
  ) async {
    await pumpPlayer(tester);
    await next(tester, 30);
    final list = queueRect(tester);
    final r = tester.getRect(queueRow('Track 31'));
    final middle = list.top + list.height / 2;
    // Within a fifth of the panel's height of the middle, not pinned to an
    // edge the list happened to stop at.
    expect((r.center.dy - middle).abs(), lessThan(list.height / 5));
  });

  testWidgets('a row shows its cover, and a row without one keeps the note', (
    tester,
  ) async {
    final art = cover;
    await pumpPlayer(tester, tracks: 4, covers: {1: art, 3: art});
    final list = find.byType(ReorderableListView);
    expect(
      find.descendant(of: list, matching: find.byType(Image)),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: list, matching: find.byIcon(Icons.music_note)),
      findsNWidgets(2),
    );
  });

  testWidgets(
    'a row with no cover keeps a legible note tile, not an empty box',
    (tester) async {
      await pumpPlayer(tester, tracks: 3, covers: {0: cover});
      final list = find.byType(ReorderableListView);
      final note = tester.widget<Icon>(
        find
            .descendant(of: list, matching: find.byIcon(Icons.music_note))
            .first,
      );
      // A glyph at 8px on a fill that matches the row reads as an empty box; the
      // note tile is 0.4 of the 28px tile and carries the panel fill behind it.
      expect(note.size, closeTo(28 * 0.4, 0.01));
      final tile = tester.widget<Container>(
        find
            .ancestor(
              of: find
                  .descendant(of: list, matching: find.byIcon(Icons.music_note))
                  .first,
              matching: find.byType(Container),
            )
            .first,
      );
      final deco = tile.decoration! as BoxDecoration;
      expect(deco.color, isNot(Colors.transparent));
      expect(tile.constraints!.maxWidth, closeTo(28, 0.01));
    },
  );

  testWidgets('the row number reads left to right, even in Arabic', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await pumpPlayer(tester, tracks: 3);
    final list = find.byType(ReorderableListView);
    final numText = tester.widget<Text>(
      find.descendant(of: list, matching: find.text('2.')).first,
    );
    // Without an explicit direction the full stop is reordered to ".2".
    expect(numText.textDirection, TextDirection.ltr);
  });

  testWidgets('the thumbnail keeps its place when a row starts playing', (
    tester,
  ) async {
    final art = cover;
    await pumpPlayer(tester, tracks: 4, covers: {2: art});
    final list = find.byType(ReorderableListView);
    final before = tester.getRect(
      find.descendant(of: list, matching: find.byType(Image)),
    );
    await next(tester, 1);
    final after = tester.getRect(
      find.descendant(of: list, matching: find.byType(Image)),
    );
    // The glyph takes the number's slot, not the art's: same width, same place.
    expect(after.left, closeTo(before.left, 0.01));
    expect(after.width, closeTo(before.width, 0.01));
  });

  testWidgets('in Arabic the thumbnail sits on the leading edge, the right', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    final art = cover;
    await pumpPlayer(tester, tracks: 4, covers: {0: art});
    final list = find.byType(ReorderableListView);
    final thumb = tester.getRect(
      find.descendant(of: list, matching: find.byType(Image)),
    );
    final title = tester.getRect(queueRow('Track 1'));
    expect(thumb.center.dx, greaterThan(title.center.dx));
    expect(thumb.right, greaterThan(420 - 60));
  });

  // The reveal on a window that is barely taller than one row. At 420x480 with 2x
  // text the queue viewport is 50 tall and a row is 39, so the scroll has almost
  // no room to work in: the reveal centres the playing row by subtracting half the
  // leftover, and when the leftover is smaller than the row that arithmetic has
  // nowhere to go. Measured: after thirty next-taps the list is 174..224 and row
  // 31 is 179.5..218.5 - the whole row inside the viewport, top and bottom.
  //
  // This is a guard, not a trap: the same assertions already fail at 420x820 when
  // the reveal is removed, and a short window changes the numbers rather than the
  // mechanism.
  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 480), 2.0, GxLang.en),
    (const Size(420, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('a track change brings its row into a one-row viewport at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x in $lang',
        (tester) async {
      await pumpPlayer(tester, size: c.$1, scale: c.$2, lang: c.$3);
      final list = queueRect(tester);
      await next(tester, 30);
      final row = find.descendant(
          of: find.byType(ReorderableListView),
          matching: find.text('Track 31'));
      expect(row, findsOneWidget,
          reason: 'the playing row was never brought into the queue at all');
      final r = tester.getRect(row.first);
      // ignore: avoid_print
      print('short reveal ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: list ${list.top.toStringAsFixed(0)}..'
          '${list.bottom.toStringAsFixed(0)} (${list.height.toStringAsFixed(0)}), '
          'row ${r.top.toStringAsFixed(0)}..${r.bottom.toStringAsFixed(0)} '
          '(${r.height.toStringAsFixed(0)})');
      expect(r.top, greaterThanOrEqualTo(list.top - 0.5),
          reason: 'the playing row starts ${list.top - r.top} px above the '
              'queue viewport');
      expect(r.bottom, lessThanOrEqualTo(list.bottom + 0.5),
          reason: 'the playing row ends ${r.bottom - list.bottom} px below the '
              'queue viewport, in a viewport ${list.height} tall for a '
              '${r.height} row');
    });
  }

  // The reveal while it is still moving. Two changes in quick succession: the
  // first starts an animation, the second arrives mid-flight. The guarantee is
  // one sentence - the queue ends on the row that is playing now, not the one the
  // first animation was heading for - and it is the thing a person would notice
  // as "the queue jumped to the wrong track" if it broke.
  //
  // Measured at 420x820: one tap, a 40 ms pump so the animation is running, then
  // thirty taps 20 ms apart, then settle. The playing row (Track 32) ends at
  // 389..409 inside the list 210..588, and Track 2 is not built at all. Nothing
  // found; the case is here because "does the second change win" is a question
  // nobody had asked.
  //
  // Plant: `if (_queueScroll.position.isScrollingNotifier.value) return;` at the
  // top of _revealCurrent - a reveal that refuses to interrupt itself - and this
  // case fails with the playing row outside the list.
  testWidgets('a change during the reveal animation lands on the row that is '
      'playing', (tester) async {
    await pumpPlayer(tester);
    final list = queueRect(tester);
    await tester.tap(find.byTooltip(tr('Next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    for (var i = 0; i < 30; i++) {
      await tester.tap(find.byTooltip(tr('Next')));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    final playing = queueRow('Track 32');
    expect(playing, findsOneWidget,
        reason: 'the row that is playing was not in the queue at all');
    final r = tester.getRect(playing.first);
    // ignore: avoid_print
    print('in-flight reveal: list ${list.top.toStringAsFixed(0)}..'
        '${list.bottom.toStringAsFixed(0)}, playing row '
        '${r.top.toStringAsFixed(0)}..${r.bottom.toStringAsFixed(0)}');
    expect(r.top, greaterThanOrEqualTo(list.top - 0.5),
        reason: 'the playing row starts ${list.top - r.top} px above the queue');
    expect(r.bottom, lessThanOrEqualTo(list.bottom + 0.5),
        reason: 'the playing row ends ${r.bottom - list.bottom} px below the '
            'queue: the animation that was already running won');
  });
}
