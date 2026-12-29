import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/seek_slider.dart';

import 'support.dart';

/// The keyboard's order through the top bar is a list of numbers the code
/// declares, so the order is asserted directly instead of being inferred from
/// where the boxes landed.
///
/// The two things this keeps apart: the numbers are the design's order, and the
/// layout is what draws it. A control inserted between two others gets a number
/// between theirs, and the test says so without re-measuring anything.
void main() {
  setUpAll(loadTestFonts);

  test('the top bar slots are distinct and read in design order', () {
    const order = <String, int>{
      'mini toggle': FocusSlots.topBarMiniToggle,
      'search': FocusSlots.topBarSearch,
      'equalizer': FocusSlots.topBarEqualizer,
      'appearance': FocusSlots.topBarAppearance,
      'playlists': FocusSlots.topBarPlaylists,
      'more': FocusSlots.topBarMore,
      // The window's own controls come after the app's, in the order a caption
      // reads: dash, tray, square, X.
      'window dash': FocusSlots.topBarWindowMinimize,
      'window tray': FocusSlots.topBarWindowMinimizeToTray,
      'window square': FocusSlots.topBarWindowMaximize,
      'window close': FocusSlots.topBarWindowClose,
    };
    final numbers = order.values.toList();
    expect(numbers.toSet(), hasLength(numbers.length),
        reason: 'two controls share a slot: $order');
    for (var i = 1; i < numbers.length; i++) {
      expect(numbers[i], greaterThan(numbers[i - 1]),
          reason: 'the top bar slots are out of design order: $order');
    }
    // The sections do not overlap, so a number from one can never sort into
    // another: the top bar comes before search and sort, which comes before the
    // queue, the player control and the transport.
    expect(FocusSlots.topBarWindowClose, lessThan(FocusSlots.searchSortBase));
    expect(FocusSlots.searchSortBase, lessThan(FocusSlots.queueBase));
    expect(FocusSlots.queueBase, lessThan(FocusSlots.playerControlBase));
    expect(FocusSlots.playerControlBase, lessThan(FocusSlots.transportBase));
    // The seek row's two controls, in the order the row reads: the bar, then
    // the readout that flips between elapsed and remaining.
    expect(FocusSlots.playerControlSeek,
        lessThan(FocusSlots.playerControlRemaining));
    expect(FocusSlots.playerControlRemaining,
        lessThan(FocusSlots.transportBase));
    // The tools row under the seek bar: speed, sleep, A-B, in that order.
    expect(FocusSlots.playerControlRemaining,
        lessThan(FocusSlots.playerControlSpeed));
    expect(FocusSlots.playerControlSpeed, lessThan(FocusSlots.playerControlSleep));
    expect(FocusSlots.playerControlSleep, lessThan(FocusSlots.playerControlLoop));
    expect(FocusSlots.playerControlLoop, lessThan(FocusSlots.transportBase));
  });

  test('the transport slots read in the order the row does', () {
    const order = <String, int>{
      'shuffle': FocusSlots.transportShuffle,
      'previous': FocusSlots.transportPrevious,
      'play/pause': FocusSlots.transportPlayPause,
      'next': FocusSlots.transportNext,
      'repeat': FocusSlots.transportRepeat,
      'mute': FocusSlots.transportMute,
      'volume': FocusSlots.transportVolume,
    };
    final numbers = order.values.toList();
    expect(numbers.toSet(), hasLength(numbers.length),
        reason: 'two transport controls share a slot: $order');
    for (var i = 1; i < numbers.length; i++) {
      expect(numbers[i], greaterThan(numbers[i - 1]),
          reason: 'the transport slots are out of order: $order');
    }
    expect(numbers.first, greaterThanOrEqualTo(FocusSlots.transportBase),
        reason: 'the transport has to sort after the sections above it');
  });

  testWidgets('Tab visits the top bar in the declared order', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Where each top-bar control is drawn, by the slot it declares. The test
    // reads the drawn boxes only to tell which control the keyboard is on; the
    // order it checks against comes from the constants above.
    Finder byIcon(IconData icon) => find.byWidgetPredicate(
          (w) => w is GxIconButton && glyphOf(w.icon) == icon,
          description: 'the button drawn with $icon',
        );
    final stops = <int, Finder>{
      FocusSlots.topBarMiniToggle: find.byKey(const ValueKey('mini-toggle')),
      FocusSlots.topBarSearch: byIcon(Icons.search),
      FocusSlots.topBarEqualizer: byIcon(Icons.tune),
      FocusSlots.topBarAppearance: byIcon(Icons.palette),
      FocusSlots.topBarPlaylists: find.byKey(const ValueKey('playlist-menu-button')),
      FocusSlots.topBarMore: find.byKey(const ValueKey('more-menu-button')),
    };
    final drawn = <Rect, int>{};
    for (final e in stops.entries) {
      drawn[tester.getRect(e.value)] = e.key;
    }
    expect(drawn, hasLength(stops.length),
        reason: 'two top-bar controls are drawn in the same place: $drawn');

    final seen = <int>[];
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 60));
      final node = FocusManager.instance.primaryFocus;
      final ro = node?.context?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      // The focused node is the button's inner focus box, which can be a
      // little smaller than the button's own box, so the stop is matched by
      // which drawn box contains the focus rather than by equal rects.
      final slot = drawn.entries
          .where((e) => e.key.inflate(1).contains(rect.center))
          .map((e) => e.value)
          .firstOrNull;
      if (slot != null && !seen.contains(slot)) seen.add(slot);
    }
    final expected = stops.keys.toList()..sort();
    expect(seen, expected,
        reason: 'Tab did not walk the top bar in the order the slots declare: '
            'visited $seen, declared $expected');
  });

  testWidgets('Tab visits the transport in the declared order', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder byIcon(IconData icon) => find.byWidgetPredicate(
          (w) => w is GxIconButton && glyphOf(w.icon) == icon,
          description: 'the button drawn with $icon',
        );
    final stops = <int, Finder>{
      FocusSlots.transportShuffle: byIcon(Icons.shuffle),
      FocusSlots.transportPrevious: byIcon(Icons.skip_previous),
      FocusSlots.transportPlayPause: byIcon(Icons.play_circle_fill),
      FocusSlots.transportNext: byIcon(Icons.skip_next),
      FocusSlots.transportRepeat: byIcon(Icons.repeat),
      FocusSlots.transportMute: byIcon(Icons.volume_up),
      FocusSlots.transportVolume: find.byKey(const ValueKey('volume-slider')),
    };
    final drawn = <Rect, int>{};
    for (final e in stops.entries) {
      drawn[tester.getRect(e.value)] = e.key;
    }
    expect(drawn, hasLength(stops.length),
        reason: 'two transport controls are drawn in the same place: $drawn');

    // Enough stops to reach the transport from the top of the page and see
    // every one of its controls at least once.
    final seen = <int>[];
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 30));
      final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      final slot = drawn.entries
          .where((e) => e.key.inflate(2).contains(rect.center))
          .map((e) => e.value)
          .firstOrNull;
      if (slot != null && !seen.contains(slot)) seen.add(slot);
    }
    final expected = stops.keys.toList()..sort();
    expect(seen, expected,
        reason: 'Tab did not walk the transport in the order the slots declare: '
            'visited $seen, declared $expected');
  });

  testWidgets('the page visits its sections in the order the design reads', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder byIcon(IconData icon) => find.byWidgetPredicate(
          (w) => w is GxIconButton && glyphOf(w.icon) == icon,
          description: 'the button drawn with $icon',
        );
    // The search bar only exists while it is open, so open it the way a person
    // does: the button in the top bar.
    await tester.tap(byIcon(Icons.search));
    await tester.pumpAndSettle();

    final stops = <Rect, int>{
      tester.getRect(find.byKey(const ValueKey('mini-toggle'))):
          FocusSlots.topBarMiniToggle,
      tester.getRect(byIcon(Icons.tune)): FocusSlots.topBarEqualizer,
      tester.getRect(find.byKey(const ValueKey('playlist-menu-button'))):
          FocusSlots.topBarPlaylists,
      tester.getRect(find.byKey(const ValueKey('more-menu-button'))):
          FocusSlots.topBarMore,
      tester.getRect(find.byType(TextField)): FocusSlots.searchSortSearch,
      tester.getRect(find.byKey(const ValueKey('seek-slider'))):
          FocusSlots.playerControlSeek,
      tester.getRect(byIcon(Icons.skip_previous)):
          FocusSlots.transportPrevious,
      tester.getRect(byIcon(Icons.skip_next)): FocusSlots.transportNext,
      tester.getRect(byIcon(Icons.volume_up)): FocusSlots.transportMute,
    };

    final sections = <int>[];
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 30));
      final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) continue;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      final slot = stops.entries
          .where((e) => e.key.inflate(2).contains(rect.center))
          .map((e) => e.value)
          .firstOrNull;
      // A stop with no number yet - the queue rows - says nothing about the
      // sections, so it is skipped rather than counted as out of order.
      if (slot == null) continue;
      final section = slot ~/ 100 * 100;
      if (sections.isEmpty || sections.last != section) sections.add(section);
    }
    expect(sections, hasLength(greaterThan(2)),
        reason: 'the walk did not reach enough sections to say anything: '
            '$sections');
    // Tab wraps from the last stop back to the first, so the walk is a circle:
    // it is read from the top bar round, and then it has to climb the whole way.
    final from = sections.indexOf(
      sections.reduce((a, b) => a < b ? a : b),
    );
    final walk = [...sections.sublist(from), ...sections.sublist(0, from)];
    for (var i = 1; i < walk.length; i++) {
      expect(walk[i], greaterThan(walk[i - 1]),
          reason: 'Tab went back up the page: the sections were visited '
              '$walk from the top bar, and the design reads them top bar, '
              'search, queue, player control, transport');
    }
    // The seek bar is not in this list: with nothing playing it is disabled and
    // takes no focus, so the player-control section has no reachable stop yet.
    expect(walk.first, FocusSlots.topBarMiniToggle ~/ 100 * 100);
  });

  testWidgets('the controls that were mouse-only are Tab stops now', (
    tester,
  ) async {
    // The remaining-time label and the window's two buttons shipped as bare
    // GestureDetectors: no focus node, no key handling, no way in from a
    // keyboard. They are Tab stops that answer Enter now, and this is the test
    // that says so against the real page.
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final port = FakeFramePort();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          frame: port,
          frameMode: GxFrameMode.custom,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stops = <String, Rect>{
      'remaining-time': tester.getRect(find.byKey(const ValueKey('remaining-toggle'))),
      'window-minimize': tester.getRect(find.byKey(const ValueKey('window-minimize'))),
      'window-minimize-to-tray':
          tester.getRect(find.byKey(const ValueKey('window-minimize-to-tray'))),
      'window-maximize': tester.getRect(find.byKey(const ValueKey('window-maximize'))),
      'window-close': tester.getRect(find.byKey(const ValueKey('window-close'))),
    };
    String? atFocusedStop() {
      final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize) return null;
      final rect = ro.localToGlobal(Offset.zero) & ro.size;
      for (final e in stops.entries) {
        if (e.value.inflate(2).contains(rect.center)) return e.key;
      }
      return null;
    }

    final reached = <String>{};
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 30));
      final stop = atFocusedStop();
      if (stop != null) reached.add(stop);
    }
    expect(
        reached,
        containsAll(<String>[
          'window-minimize',
          'window-minimize-to-tray',
          'window-maximize',
          'window-close',
        ]),
        reason: 'a keyboard cannot reach every window button: $reached');
    expect(reached, contains('remaining-time'),
        reason: 'a keyboard cannot reach the remaining-time label: $reached');

    // And Enter does what a press does: the close button closes.
    for (var i = 0; i < 40 && atFocusedStop() != 'window-close'; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(atFocusedStop(), 'window-close',
        reason: 'the walk could not put focus on the close button again');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(port.calls, contains('close'),
        reason: 'Enter on the close button has to close the window: '
            '${port.calls}');
  });

  testWidgets('the remaining-time label toggles on Enter', (tester) async {
    var toggles = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GxSeekSlider(
            sliderKey: const ValueKey('seek-slider'),
            position: Duration.zero,
            duration: const Duration(minutes: 3),
            showRemaining: false,
            onToggleRemaining: () => toggles++,
            label: (text, preview) => Text(text),
            onSeek: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final target = find.byKey(const ValueKey('remaining-toggle'));
    final rect = tester.getRect(target);
    for (var i = 0; i < 6; i++) {
      final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
      if (ro is RenderBox &&
          ro.hasSize &&
          rect.inflate(2).contains((ro.localToGlobal(Offset.zero) & ro.size).center)) {
        break;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(toggles, 1,
        reason: 'Enter on the remaining-time label has to toggle it');
  });

  testWidgets('the queue is one Tab stop and the arrows walk its rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final queue = tester.getRect(find.byKey(const ValueKey('queue-body')));
    Rect focused() {
      final ro = FocusManager.instance.primaryFocus!.context!.findRenderObject()!
          as RenderBox;
      return ro.localToGlobal(Offset.zero) & ro.size;
    }

    // The page's root node is the size of the window and holds the focus until
    // the first Tab, so "inside the queue" means a box no bigger than the queue
    // that sits inside it - not merely a centre that lands in it.
    bool inQueue() {
      final r = focused();
      return r.width <= queue.width + 1 &&
          r.height <= queue.height + 1 &&
          queue.contains(r.center);
    }

    Future<void> tabUntilQueue() async {
      for (var i = 0; i < 20 && !inQueue(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> shiftTab() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 40));
    }

    await tabUntilQueue();
    expect(inQueue(), isTrue, reason: 'the keyboard never reached the queue');

    // One stop: the next Tab is outside the queue.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 40));
    expect(inQueue(), isFalse,
        reason: 'the queue cost more than one Tab stop going forwards');

    // And no trap going back, which is the direction that broke when focus was
    // handed to a row: Shift-Tab has to get above the queue.
    var above = false;
    for (var i = 0; i < 12; i++) {
      await shiftTab();
      if (focused().top < queue.top - 1) {
        above = true;
        break;
      }
    }
    expect(above, isTrue,
        reason: 'Shift-Tab never got above the queue: the walk is trapped '
            'inside it');

    // Back in, and the arrows walk the rows. The cursor is drawn, not inferred:
    // one row carries the outline, and Down moves it one row down.
    await tabUntilQueue();
    expect(inQueue(), isTrue, reason: 'the keyboard did not come back to the queue');
    final cursor = find.byKey(const ValueKey('queue-cursor'));
    expect(cursor, findsOneWidget,
        reason: 'the queue has focus but no row is marked as the cursor');
    final beforeTop = tester.getRect(cursor).top;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getRect(cursor).top, greaterThan(beforeTop),
        reason: 'Down did not move the cursor down a row');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getRect(cursor).top, beforeTop,
        reason: 'Up did not put the cursor back where it was');

    // The trailing-edge arrow opens that row's menu, Escape closes it, and the
    // queue still has the focus afterwards.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsWidgets,
        reason: 'the trailing-edge arrow did not open the row menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing,
        reason: 'Escape did not close the row menu');
    expect(inQueue(), isTrue, reason: 'the queue lost focus after the menu');
  });

  testWidgets('the numbers, not the layout, decide the order', (tester) async {
    // The control: two buttons drawn in one order and numbered in the other.
    // A check that measured boxes would call this correct; the numbers have to
    // win, which is the whole point of declaring them.
    Future<List<String>> walk(int firstSlot, int secondSlot) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              // A new tree per walk: a policy that sorted a previous set of
              // numbers must not be what the second walk measures.
              child: Column(
                key: ValueKey('$firstSlot-$secondSlot'),
                children: [
                  GxFocusSlot(
                    slot: firstSlot,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('drawn first'),
                    ),
                  ),
                  GxFocusSlot(
                    slot: secondSlot,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('drawn second'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final firstRect = tester.getRect(find.text('drawn first'));
      final visited = <String>[];
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 60));
        final ro = FocusManager.instance.primaryFocus?.context?.findRenderObject();
        if (ro is! RenderBox) continue;
        final rect = ro.localToGlobal(Offset.zero) & ro.size;
        visited.add(rect.center.dy < firstRect.center.dy + 1 &&
                rect.center.dy > firstRect.center.dy - 1
            ? 'drawn first'
            : 'drawn second');
      }
      return visited;
    }

    expect(
      await walk(FocusSlots.topBarSearch, FocusSlots.topBarMiniToggle),
      ['drawn second', 'drawn first'],
      reason: 'the lower number has to be visited first even when it is drawn '
          'second',
    );
    expect(
      await walk(FocusSlots.topBarMiniToggle, FocusSlots.topBarSearch),
      ['drawn first', 'drawn second'],
      reason: 'and swapping the numbers swaps the order, so the numbers are '
          'what the check is reading',
    );
  });
}
