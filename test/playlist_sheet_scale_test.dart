import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

import 'package:path/path.dart' as p;

/// The playlist sheet at the two narrowest widths, in Arabic, at both ends of
/// the list: nothing to choose from, and thirty lists whose names are long.
///
/// Measured first, in run 47661031200, and the numbers are why this file
/// exists. At 320x568 the sheet is 400px tall and holds a header, four smart
/// lists at 64px each, the playlist rows, and the two rows that make one. The
/// empty state's title sat at 612.8, forty-five pixels below the sheet's own
/// bottom edge, and both "make one" rows were never built at all: they were
/// past the end of the scroll, so the message telling the user to use them
/// pointed at widgets that did not exist. At 280x700 the title squeezed in and
/// the message did not.
///
/// So the two rows are pinned below the scroll area and the empty state moved
/// above the smart lists. These tests hold both, and hold the row title to a
/// usable width beside its actions menu.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  const names = <String>[
    'أغاني الصباح الباكر على الطريق السريع',
    'موسيقى هادئة للعمل والتركيز العميق',
    'حفلات قديمة من الثمانينيات لا تنسى',
  ];

  GxLibrary libWith(int playlists) {
    final l = GxLibrary();
    for (final t in demoTracks()) {
      l.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
    }
    for (var i = 0; i < playlists; i++) {
      l.createPlaylist(
        '${names[i % names.length]} ${i + 1}',
        paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
        id: 'p$i',
      );
    }
    return l;
  }

  Future<GlobalKey> open(
    WidgetTester tester,
    GxLibrary lib,
    Size size,
  ) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-chip')));
    await tester.pumpAndSettle();
    return key;
  }

  /// Inside the sheet's own visible area, not merely built: a row below the
  /// sheet's bottom edge is a row the user cannot see or tap.
  void expectInSheet(WidgetTester tester, Finder f, String what) {
    expect(f, findsOneWidget, reason: '$what is not built at all');
    final r = tester.getRect(f);
    final sheet = tester.getRect(find.byType(BottomSheet));
    expect(r.top, greaterThanOrEqualTo(sheet.top - 0.5),
        reason: '$what starts above the sheet');
    expect(r.bottom, lessThanOrEqualTo(sheet.bottom + 0.5),
        reason: '$what runs past the sheet bottom edge');
  }

  for (final entry in const <String, Size>{
    '320x568': Size(320, 568),
    '280x700': Size(280, 700),
  }.entries) {
    final label = entry.key;
    final size = entry.value;

    testWidgets('no playlists at $label says so, and says what to do', (
      tester,
    ) async {
      final key = await open(tester, libWith(0), size);
      expect(tester.takeException(), isNull);

      expectInSheet(tester, find.text(tr('No playlists yet')), 'the title');
      expectInSheet(
        tester,
        find.text(tr('Make one from the queue, or start an empty one.')),
        'the message',
      );
      // The message names two rows. Both have to be on screen, or the sheet is
      // telling the user to tap something it did not show them.
      expectInSheet(
        tester,
        find.byKey(const ValueKey('new-from-queue')),
        'the from-the-queue row',
      );
      expectInSheet(
        tester,
        find.byKey(const ValueKey('new-empty')),
        'the empty-playlist row',
      );
      if (dir.isNotEmpty) {
        await savePng(tester, key, p.join(dir, 'sheet_empty_${label}_ar.png'));
      }
    });

    testWidgets('thirty long Arabic names at $label keep the way out on screen', (
      tester,
    ) async {
      await open(tester, libWith(30), size);
      expect(tester.takeException(), isNull);

      // Thirty rows scroll; the way to make a thirty-first does not scroll away
      // with them.
      expectInSheet(
        tester,
        find.byKey(const ValueKey('new-from-queue')),
        'the from-the-queue row',
      );
      expectInSheet(
        tester,
        find.byKey(const ValueKey('new-empty')),
        'the empty-playlist row',
      );
      // And the two rows sit below the list, not on top of it.
      expect(
        tester.getRect(find.byKey(const ValueKey('new-from-queue'))).top,
        greaterThan(tester.getRect(find.byKey(const ValueKey('pl-p0'))).top),
      );
    });

    testWidgets('a long name is cut, not crushed, at $label', (tester) async {
      await open(tester, libWith(30), size);
      final title = find.descendant(
        of: find.byKey(const ValueKey('pl-p0')),
        matching: find.byType(Text),
      );
      final t = tester.widgetList<Text>(title).first;
      expect(t.maxLines, 1);
      expect(t.overflow, TextOverflow.ellipsis);
      // Measured before the change: 158 of 320 and 118 of 280 went to the
      // name. A third of the row is the floor that keeps a name readable
      // beside the missing-file mark and the actions menu.
      expect(
        tester.getRect(title.first).width,
        greaterThan(size.width * 0.35),
        reason: 'the name is squeezed to less than a third of the row',
      );
    });
  }

  testWidgets('the chips stay put and still flick the list', (tester) async {
    // Two invariants at once: the filter bar does not move while the list
    // scrolls under it, and a thumb resting on it can still flick the list.
    // Pinning the bar outside the scrollable would give the first and lose
    // the second, which is why it is a pinned sliver instead.
    await open(tester, libWith(30), const Size(320, 568));
    final list = find.byKey(const ValueKey('sheet-list'));
    final chip = tester.getRect(find.byKey(const ValueKey('smart-favorites')));
    // The list's own offset, not a row's position: a row can scroll out of the
    // built range, the scroll position cannot.
    double offset() => tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position
        .pixels;

    expect(offset(), 0);
    // A pinned sliver holds still once it reaches the top of the list, so it is
    // measured from there and not from its resting place under the title: the
    // first drag scrolls the title away and parks the bar, the second drag
    // proves it does not go with the list.
    await tester.drag(list, const Offset(0, -200));
    await tester.pumpAndSettle();
    final parked = tester.getRect(find.byKey(const ValueKey('smart-favorites')));
    final parkedOffset = offset();
    expect(parked.top, lessThan(chip.top),
        reason: 'the bar never reached the top of the list');
    await tester.drag(list, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(offset(), greaterThan(parkedOffset + 100),
        reason: 'the list did not scroll under the pinned bar');
    expect(
      tester.getRect(find.byKey(const ValueKey('smart-favorites'))),
      parked,
      reason: 'the filter bar moved with the list',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a thumb resting on a chip still flicks the list', (tester) async {
    // The chip row scrolls sideways inside a sheet that scrolls up and down.
    // A vertical drag that starts on a chip has to move the list, or the
    // filters eat the gesture the list needs.
    await open(tester, libWith(30), const Size(320, 568));
    final before = tester.getRect(find.byKey(const ValueKey('pl-p0'))).top;
    await tester.drag(
      find.byKey(const ValueKey('smart-favorites')),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    final after = tester.getRect(find.byKey(const ValueKey('pl-p0'))).top;
    // A 120px drag moves the list about 100: the first 20 is touch slop, which
    // the list is entitled to keep. What matters is that the list moved at all.
    expect(before - after, greaterThan(60),
        reason: 'the list did not move: the chip row took the vertical drag');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chip row starts at the start, which in Arabic is the right',
      (tester) async {
    await open(tester, libWith(30), const Size(320, 568));
    final first = tester.getRect(find.byKey(const ValueKey('smart-favorites')));
    final second = tester.getRect(find.byKey(const ValueKey('smart-mostPlayed')));
    // Right to left: the first filter is the rightmost chip, and the strip is
    // at its start rather than scrolled to the end. The fourth chip is off the
    // left edge at this width, which is what a horizontal strip should do.
    expect(first.right, greaterThan(second.right));
    expect(find.byKey(ValueKey('smart-${GxSmart.values.last.name}')), findsNothing);
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('smart-chips')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.pixels, 0);
    expect(tester.takeException(), isNull);
  });
}
