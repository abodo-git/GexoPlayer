import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The library's playlist-actions menu at a large text setting and at the
/// medium floor.
///
/// Every playlist row carries a popup menu: rename, duplicate, remove missing,
/// dedupe, delete. Its items are three fixed short labels - the playlist's name
/// is on the row behind it, not in the menu - so the inputs that can move it are
/// the text size and the window.
///
/// Two plants moved nothing: a 300px offset that should have pushed the menu off
/// the right edge, and a 2000px width constraint that should have let it size to
/// content. Both left every item inside, because PopupMenuButton clamps itself
/// to the screen - which is what test/menu_clamp.dart already says about it and
/// why MenuAnchor needed the cap that this button did not. So this file is a
/// guard against a future change dropping that behaviour, not a live constraint,
/// and it is recorded that way rather than as a plant that was moved until it
/// failed.
///
/// Threshold, named first: at each case every menu item is fully inside the
/// window, every label is inside its item, nothing overflows, and the menu drew
/// at least the three items it always has - rename, duplicate and delete. The
/// remove-missing and remove-duplicates items appear only when there is
/// something to remove, so a fresh playlist shows three and that is not a fault.
Future<void> openRowMenu(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
  }
  lib.createPlaylist(
    'قائمة الأغاني الطويلة جداً التي لا تنتهي أبداً على الطريق السريع',
    paths: const ['/demo/blue_hour.mp3'],
    id: 'p0',
  );
  // The scaler above the app: the menu is a route, built by the navigator
  // above the home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: lib,
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
  final tab = find.text(tr('Playlists')).first;
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(tr('Playlist actions')).first);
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
    testWidgets('the library row menu fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openRowMenu(tester, c.$1, c.$2);

      final items = find.byType(PopupMenuItem<String>);
      final count = items.evaluate().length;
      expect(count, greaterThan(0),
          reason: 'the row menu drew no item to measure');
      final arrived = MediaQuery.textScalerOf(
        tester.element(items.first),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the row menu: $arrived for '
              'a 10px unit');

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
        print('row menu item ${r.left.toStringAsFixed(0)}..'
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
        }
      }
      // ignore: avoid_print
      print('row menu at ${c.$1.width.toInt()}x${c.$1.height.toInt()} ${c.$2}x: '
          '$count items, ${outside.length} outside');

      expect(count, greaterThanOrEqualTo(3),
          reason: 'the row menu drew $count items - rename, duplicate and '
              'delete are always there');
      expect(outside, isEmpty,
          reason: 'these items are outside the window: ${outside.join(", ")}');
      expect(tester.takeException(), isNull,
          reason: 'the row menu overflowed at ${c.$2}x text');
    });
  }
}
