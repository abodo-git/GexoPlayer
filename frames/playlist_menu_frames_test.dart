// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/menu_clamp.dart';
import '../test/support.dart';

/// The playlist menu at the top of the player, in Arabic, at the two narrowest
/// widths: with nothing saved (the state a fresh install shows, which must be
/// four actions plus Clear and no name rows) and with three saved names.
///
/// A menu that opens under a top button has two real risks in RTL: it can drop
/// off the wrong edge of the screen, and its items can read in the wrong
/// direction. Both are measured here rather than eyeballed.
const _names = <String>[
  'أغاني الصباح الباكر على الطريق السريع',
  'موسيقى هادئة للعمل والتركيز العميق',
  'حفلات قديمة من الثمانينيات لا تنسى',
];

/// A name long enough to be real: the frames' names with another clause on the
/// end, which is what a person types when the playlist is for something
/// specific.
const _longName =
    'أغاني الصباح الباكر على الطريق السريع قبل أن يزول اللون من السماء تماما '
    'والضوء يصير رماديا';

GxLibrary _lib(int playlists) {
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
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  Future<GlobalKey> open(WidgetTester tester, GxLibrary lib, Size size) async {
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
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    // The measurements below are prints; this is the gate. A menu that hangs
    // off an edge fails here rather than in a log nobody reads.
    expectMenuInsideWindow(
      tester,
      find.byKey(const ValueKey('plmenu-library')),
    );
    return key;
  }

  /// The menu's own surface: the nearest Material above its first item.
  Rect menuRect(WidgetTester tester) => tester.getRect(
    find
        .ancestor(
          of: find.byKey(const ValueKey('plmenu-library')),
          matching: find.byType(Material),
        )
        .first,
  );

  /// Where the menu sits relative to the button that opened it. A menu centred
  /// on the screen reads as a dialog, and one that moves with the number of
  /// rows lands somewhere new every time a playlist is added.
  void anchor(WidgetTester tester, String label, Size size) {
    final button = tester.getRect(
      find.byKey(const ValueKey('playlist-menu-button')),
    );
    final m = menuRect(tester);
    // Arabic: the trailing edge is the left one.
    debugPrint(
      'INK anchor @$label: button=(${button.left.toStringAsFixed(1)},'
      '${button.top.toStringAsFixed(1)} ${button.width.toStringAsFixed(1)}x'
      '${button.height.toStringAsFixed(1)}) '
      'menu=(${m.left.toStringAsFixed(1)},${m.top.toStringAsFixed(1)} '
      '${m.width.toStringAsFixed(1)}x${m.height.toStringAsFixed(1)}) '
      'trailingDelta=${(m.left - button.left).toStringAsFixed(1)} '
      'belowButton=${(m.top - button.bottom).toStringAsFixed(1)} '
      'inside=${m.left >= -0.5 && m.right <= size.width + 0.5 && m.top >= -0.5}',
    );
  }

  void item(String label, WidgetTester tester, String key, Size size) {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      debugPrint('FRAME $label: absent');
      return;
    }
    final r = tester.getRect(f.first);
    final inside = r.left >= -0.5 &&
        r.right <= size.width + 0.5 &&
        r.top >= -0.5 &&
        r.bottom <= size.height + 0.5;
    debugPrint(
      'FRAME $label: top=${r.top.toStringAsFixed(1)} '
      'bottom=${r.bottom.toStringAsFixed(1)} '
      'h=${r.height.toStringAsFixed(1)} '
      'left=${r.left.toStringAsFixed(1)} '
      'right=${r.right.toStringAsFixed(1)} onScreen=$inside',
    );
  }

  for (final entry in const <String, Size>{
    '320x568': Size(320, 568),
    '280x700': Size(280, 700),
  }.entries) {
    final label = entry.key;
    final size = entry.value;

    testWidgets('FRAME menu with nothing saved at $label', (tester) async {
      final key = await open(tester, _lib(0), size);
      final menu = tester.getRect(find.byType(PopupMenuItem<String>).first);
      debugPrint(
        'INK menu-empty @$label: items='
        '${find.byType(PopupMenuItem<String>).evaluate().length} '
        'dividers=${find.byType(PopupMenuDivider).evaluate().length} '
        'firstTop=${menu.top.toStringAsFixed(1)} '
        'screenW=${size.width.toStringAsFixed(1)}',
      );
      for (final k in const [
        'plmenu-library',
        'plmenu-save',
        'plmenu-import',
        'plmenu-export',
        'plmenu-clear',
      ]) {
        item('$k @$label', tester, k, size);
      }
      // The button's own target, and where the menu sits under it.
      final button = tester.getRect(
        find.byKey(const ValueKey('playlist-menu-button')),
      );
      debugPrint(
        'INK button @$label: h=${button.height.toStringAsFixed(1)} '
        'left=${button.left.toStringAsFixed(1)} '
        'right=${button.right.toStringAsFixed(1)}',
      );
      // Right to left: the button sits at the end of the row, which is the
      // right edge, and the menu must not run off it.
      final all = find.byType(PopupMenuItem<String>);
      var maxRight = 0.0;
      var minLeft = size.width;
      for (var i = 0; i < all.evaluate().length; i++) {
        final r = tester.getRect(all.at(i));
        if (r.right > maxRight) maxRight = r.right;
        if (r.left < minLeft) minLeft = r.left;
      }
      anchor(tester, label, size);
      debugPrint(
        'INK menu-bounds @$label: left=${minLeft.toStringAsFixed(1)} '
        'right=${maxRight.toStringAsFixed(1)} '
        'inside=${minLeft >= -0.5 && maxRight <= size.width + 0.5}',
      );
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/plmenu_empty_${label}_ar.png');
      }
    });

    testWidgets('FRAME menu with one long name at $label', (tester) async {
      final lib = GxLibrary();
      for (final t in demoTracks()) {
        lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
      }
      lib.createPlaylist(
        _longName,
        paths: const ['/demo/blue_hour.mp3'],
        id: 'long',
      );
      final key = await open(tester, lib, size);
      anchor(tester, 'long-$label', size);
      final nameRow = find.byKey(const ValueKey('plmenu-long'));
      final r = tester.getRect(nameRow.first);
      final para = tester.renderObject<RenderParagraph>(
        find.descendant(of: nameRow.first, matching: find.byType(RichText)),
      );
      debugPrint(
        'INK long-name @$label: row=(${r.left.toStringAsFixed(1)},'
        '${r.top.toStringAsFixed(1)} ${r.width.toStringAsFixed(1)}x'
        '${r.height.toStringAsFixed(1)}) '
        'ellipsised=${para.didExceedMaxLines} '
        'intrinsicWidth=${para.getMaxIntrinsicWidth(double.infinity).toStringAsFixed(0)}',
      );
      debugPrint('FRAME exception long-$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/plmenu_long_${label}_ar.png');
      }
    });

    testWidgets('FRAME menu with three saved lists at $label', (tester) async {
      final key = await open(tester, _lib(3), size);
      debugPrint(
        'INK menu-three @$label: items='
        '${find.byType(PopupMenuItem<String>).evaluate().length}',
      );
      for (var i = 0; i < 3; i++) {
        item('plmenu-p$i @$label', tester, 'plmenu-p$i', size);
      }
      item('plmenu-clear @$label', tester, 'plmenu-clear', size);
      // The name rows are user text: each has to read right to left.
      for (var i = 0; i < 3; i++) {
        final para = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(ValueKey('plmenu-p$i')),
            matching: find.byType(RichText),
          ),
        );
        debugPrint('INK name-dir plmenu-p$i @$label: ${para.textDirection}');
      }
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/plmenu_three_${label}_ar.png');
      }
    });
  }
}
