import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The playlist menu at the top of the player: one button that drops a menu
/// holding the library, the saved playlists by name, save, import and export.
///
/// The library item opens the sheet the chip already opens - the same room -
/// and a name replaces the queue through the same keep-or-drop guard, so this
/// file also holds that the second door does not become a second
/// implementation.
const _names = <String>[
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
      '${_names[i % _names.length]} ${i + 1}',
      paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
      id: 'p$i',
    );
  }
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> open(WidgetTester tester, GxLibrary lib, Size size) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          initialLibrary: lib,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
  }

  testWidgets('with nothing saved the menu is the four actions and nothing '
      'else', (tester) async {
    // A fresh install. Not an empty row, not a disabled row: four items.
    await open(tester, libWith(0), const Size(320, 568));
    expect(find.byKey(const ValueKey('plmenu-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('plmenu-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('plmenu-import')), findsOneWidget);
    expect(find.byKey(const ValueKey('plmenu-export')), findsOneWidget);
    // One divider, and it is the one that separates Clear from the benign
    // actions. Nothing separates names from actions because there are no
    // names: a divider there would be a placeholder for rows that do not exist.
    expect(find.byType(Divider), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('plmenu-p$i')), findsNothing);
    }
    // Five: the library, save, import, export and clear. Clear is an action
    // like the others and it is separated by the divider, not omitted.
    expect(find.byType(MenuItemButton), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved playlists appear by name, in the reading direction', (
    tester,
  ) async {
    await open(tester, libWith(3), const Size(320, 568));
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(ValueKey('plmenu-p$i')), findsOneWidget);
    }
    // The name is user text: it carries its own direction, so an Arabic name
    // in an Arabic app reads right to left rather than inheriting a default.
    final para = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(const ValueKey('plmenu-p0')),
        matching: find.byType(RichText),
      ),
    );
    expect(para.textDirection, TextDirection.rtl);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every item clears the 44px tap floor', (tester) async {
    await open(tester, libWith(2), const Size(280, 700));
    for (final k in const [
      'plmenu-library',
      'plmenu-p0',
      'plmenu-p1',
      'plmenu-save',
      'plmenu-import',
      'plmenu-export',
    ]) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(
        r.height,
        greaterThanOrEqualTo(44.0),
        reason: '$k is ${r.height.toStringAsFixed(1)}px tall',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the three-dot menu no longer offers any of the five', (
    tester,
  ) async {
    // A removal is only done when its absence is asserted. Without this the
    // next refactor can put Library back in the old menu and the player offers
    // the same action from two doors, which is the thing this change fixed.
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          initialLibrary: libWith(2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('more-menu-button')));
    await tester.pumpAndSettle();
    // The menu is open: Equalizer is one of the items that stayed.
    expect(find.text(tr('Equalizer')), findsOneWidget);
    for (final gone in const [
      'Playlist library',
      'Save current playlist',
      'Import M3U playlist',
      'Export as M3U',
      'Clear playlist',
    ]) {
      expect(
        find.descendant(
          of: find.byType(PopupMenuItem<String>),
          matching: find.text(tr(gone)),
        ),
        findsNothing,
        reason: '$gone belongs to the playlist menu now, not this one',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('choosing a name replaces the queue', (tester) async {
    final lib = libWith(3);
    await open(tester, lib, const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('plmenu-p1')));
    await tester.pumpAndSettle();
    if (find.text(tr('Unsaved changes')).evaluate().isNotEmpty) {
      await tester.tap(find.text(tr('Discard')));
      await tester.pumpAndSettle();
    }
    // The chip at the top names the playlist the player is on, so it is the
    // one place that says the queue was replaced rather than added to.
    expect(find.text('${_names[1]} 2'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets('clear asks first, and cancelling leaves the queue alone', (
    tester,
  ) async {
    await open(tester, libWith(1), const Size(320, 568));
    expect(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('plmenu-clear')));
    await tester.pumpAndSettle();
    // The confirm is what stands between a thumb and an empty queue.
    expect(find.byKey(const ValueKey('clear-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('clear-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clear-confirm')), findsNothing);
    expect(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
      findsOneWidget,
      reason: 'cancelling leaves the queue as it was',
    );
    expect(
      find.text(tr('Playlist cleared')),
      findsNothing,
      reason: 'nothing was cleared, so nothing says it was',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('clear confirmed empties the queue and still offers undo', (
    tester,
  ) async {
    await open(tester, libWith(1), const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('plmenu-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('clear-yes')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
      findsNothing,
    );
    expect(find.text(tr('Playlist cleared')), findsOneWidget);
    await tester.tap(find.text(tr('Undo')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('queue-row-/demo/blue_hour.mp3')),
      findsOneWidget,
      reason: 'the undo puts the queue back',
    );
  });

  testWidgets('the confirm speaks Arabic, not the English key it is looked '
      'up by', (tester) async {
    // Every string here is looked up by its English text, so the English line
    // can reach the screen only when a translation is missing. The most
    // destructive action in the player is not where a fallback belongs.
    await open(tester, libWith(1), const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('plmenu-clear')));
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('clear-confirm'));
    Finder inDialog(String s) =>
        find.descendant(of: dialog, matching: find.text(s));
    expect(
      inDialog('كل مقطع هيخرج من القائمة. تقدر ترجّعه مرة واحدة.'),
      findsOneWidget,
    );
    expect(inDialog('تفريغ'), findsOneWidget);
    expect(inDialog('إلغاء'), findsOneWidget);
    expect(
      inDialog('Every track leaves the queue. You can undo this once.'),
      findsNothing,
      reason: 'the English key is a fallback, not the copy',
    );
    expect(inDialog('Clear'), findsNothing);
    expect(inDialog('Cancel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the confirm the first tap empties the queue, which is '
      'what the cancel case is protecting', (tester) async {
    // The plant. The case above only means something if removing the confirm
    // makes it fail, and this is that page.
    PlayerPage.debugClearConfirm = false;
    addTearDown(() => PlayerPage.debugClearConfirm = true);
    await open(tester, libWith(1), const Size(320, 568));
    await tester.tap(find.byKey(const ValueKey('plmenu-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clear-confirm')), findsNothing);
    expect(
      find.text('Gexo Quartet \u00b7 Blue Hour'),
      findsNothing,
      reason: 'with the confirm removed the queue is gone on the first tap',
    );
  });
}
