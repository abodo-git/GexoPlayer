import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The playlists menu at a large text setting and at the medium layout's floor.
///
/// test/text_scale_test.dart measures this menu's item labels at 2x on a roomy
/// window. This measures the other three edges and the floor, with the hardest
/// input the menu can be given: a playlist name long enough that a menu which
/// does not give it room has to run off the window.
///
/// Threshold, named first: at each case every menu item is fully inside the
/// window, every item's label is inside its item, nothing overflows, and the
/// number of items measured is at least the five the menu always has (the
/// library entry, the saved playlist, save, import and export).
/// Added with the Arabic cases: every item's label needs no more height than the
/// item gives it, measured by intrinsic height rather than by "the label is
/// shorter than the row". The Arabic cases also guard the two ways they could
/// measure the wrong thing: the menu has to come out RTL and its labels have to
/// come out in Arabic.
///
/// Measured: six items in every case, none outside the window, labels 20 tall at
/// 1x and 40-41 at 2x, nothing squeezed. The menu does come out RTL in Arabic -
/// worth asserting rather than assuming, because a menu is built in an overlay
/// above the page and could easily keep the app's default direction.
///
/// Plant: the library item's label in a 24-tall box fires every 2x case - "a
/// label needs 40.0 and has 24.0" in English, 41 in Arabic - and leaves the 1x
/// case green.
Future<void> openMenu(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
  }
  // A name that cannot fit a 420 wide menu at 2x on one line. Whatever the menu
  // does with it - wrap, ellipsize or clip - the item it draws must stay inside
  // the window, which is the thing being measured.
  lib.createPlaylist(
    'قائمة الأغاني الطويلة جداً التي لا تنتهي أبداً على الطريق السريع',
    paths: const ['/demo/blue_hour.mp3'],
    id: 'p0',
  );
  // The scaler above the app: a menu is built in an overlay by the navigator,
  // above the home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(),
        initialLibrary: lib,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
    // The floor, both languages. The menu is the one popup here that does not
    // clamp itself, so the narrow window is where an item can hang off the edge.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the playlist menu fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openMenu(tester, c.$1, c.$2, c.$3);

      final items = find.byType(MenuItemButton);

      if (c.$3 == GxLang.ar) {
        expect(Directionality.of(tester.element(items.first)), TextDirection.rtl,
            reason: 'the menu is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(of: items.first, matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'the first item is not in Arabic');
      }
      final count = items.evaluate().length;
      final arrived = MediaQuery.textScalerOf(
        tester.element(items.first),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the menu: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final outside = <String>[];
      for (final e in items.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        final label = find.descendant(
          of: find.byWidget(e.widget),
          matching: find.byType(Text),
        );
        final text = label.evaluate().isEmpty
            ? null
            : tester.getRect(label.first);
        // ignore: avoid_print
        print('menu item ${r.left.toStringAsFixed(0)}..'
            '${r.right.toStringAsFixed(0)} x ${r.top.toStringAsFixed(0)}..'
            '${r.bottom.toStringAsFixed(0)}'
            '${text == null ? "" : ", label ${text.width.toStringAsFixed(0)}x"
                "${text.height.toStringAsFixed(0)}"}');
        if (r.left < window.left - 0.5 ||
            r.right > window.right + 0.5 ||
            r.top < window.top - 0.5 ||
            r.bottom > window.bottom + 0.5) {
          outside.add('${r.left.toStringAsFixed(0)}..'
              '${r.right.toStringAsFixed(0)}');
        }
        if (text != null) {
          expect(text.height, lessThanOrEqualTo(r.height + 0.5),
              reason: 'a label ${text.height} tall is drawn in a ${r.height} '
                  'item at ${c.$2}x');
          final rb = tester.renderObject<RenderBox>(label.first);
          final need = rb.getMaxIntrinsicHeight(rb.size.width);
          expect(need, lessThanOrEqualTo(rb.size.height + 0.5),
              reason: 'a label needs ${need.toStringAsFixed(1)} and has '
                  '${rb.size.height.toStringAsFixed(1)} at ${c.$2}x');
        }
      }
      // ignore: avoid_print
      print('menu at ${c.$1.width.toInt()}x${c.$1.height.toInt()} ${c.$2}x: '
          '$count items, ${outside.length} outside');

      expect(count, greaterThanOrEqualTo(5),
          reason: 'the menu drew $count items - the library entry, the saved '
              'playlist, save, import and export are five at least');
      expect(outside, isEmpty,
          reason: 'these items are outside the window: ${outside.join(", ")}');
      expect(tester.takeException(), isNull,
          reason: 'the playlist menu overflowed at ${c.$2}x text');
    });
  }
}
