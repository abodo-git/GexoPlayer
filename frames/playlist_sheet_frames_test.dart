// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import '../test/support.dart';

/// The playlist sheet a user opens from the player, at the two narrowest widths
/// a phone uses, in Arabic, at both ends of the list: nothing to choose from,
/// and thirty lists whose names are long.
///
/// The picker was measured this way; this sheet was not. It carries four smart
/// lists above the playlists and the two ways to make one below them, so on a
/// short screen the rows that answer "no playlists yet" can sit under the fold.
/// Prints FRAME lines and saves shots.
const _names = <String>[
  'أغاني الصباح الباكر على الطريق السريع',
  'موسيقى هادئة للعمل والتركيز العميق',
  'حفلات قديمة من الثمانينيات لا تنسى',
];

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

  /// What a finder occupies, and whether the sheet's visible area contains it.
  void report(String label, WidgetTester tester, Finder f, Rect sheet) {
    if (f.evaluate().isEmpty) {
      debugPrint('FRAME $label: absent');
      return;
    }
    final r = tester.getRect(f.first);
    final inside = r.top >= sheet.top - 0.5 && r.bottom <= sheet.bottom + 0.5;
    debugPrint(
      'FRAME $label: top=${r.top.toStringAsFixed(1)} '
      'bottom=${r.bottom.toStringAsFixed(1)} '
      'w=${r.width.toStringAsFixed(1)} '
      'insideSheet=$inside',
    );
  }

  for (final entry in const <String, Size>{
    '320x568': Size(320, 568),
    '280x700': Size(280, 700),
  }.entries) {
    final label = entry.key;
    final size = entry.value;

    testWidgets('FRAME no playlists at $label', (tester) async {
      final key = await open(tester, _lib(0), size);
      final sheet = tester.getRect(find.byType(BottomSheet));
      debugPrint(
        'FRAME sheet @$label: top=${sheet.top.toStringAsFixed(1)} '
        'bottom=${sheet.bottom.toStringAsFixed(1)} '
        'h=${sheet.height.toStringAsFixed(1)} screen=${size.height}',
      );
      report('header @$label', tester, find.text(tr('Playlists')), sheet);
      report(
        'smart-first @$label',
        tester,
        find.byKey(ValueKey('smart-${GxSmart.values.first.name}')),
        sheet,
      );
      report('empty-title @$label', tester, find.text(tr('No playlists yet')),
          sheet);
      report(
        'empty-message @$label',
        tester,
        find.text(tr('Make one from the queue, or start an empty one.')),
        sheet,
      );
      report(
        'new-from-queue @$label',
        tester,
        find.byKey(const ValueKey('new-from-queue')),
        sheet,
      );
      report(
        'new-empty @$label',
        tester,
        find.byKey(const ValueKey('new-empty')),
        sheet,
      );
      debugPrint(
        'FRAME exception @$label: ${tester.takeException()}',
      );
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/sheet_empty_${label}_ar.png');
      }
    });

    testWidgets('FRAME thirty playlists at $label', (tester) async {
      final key = await open(tester, _lib(30), size);
      final sheet = tester.getRect(find.byType(BottomSheet));
      debugPrint(
        'FRAME sheet @$label: top=${sheet.top.toStringAsFixed(1)} '
        'bottom=${sheet.bottom.toStringAsFixed(1)} '
        'h=${sheet.height.toStringAsFixed(1)} screen=${size.height}',
      );
      report('row-first @$label', tester, find.byKey(const ValueKey('pl-p0')),
          sheet);
      report(
        'new-from-queue @$label',
        tester,
        find.byKey(const ValueKey('new-from-queue')),
        sheet,
      );
      // The filters are one row of chips now: where each one sits tells us
      // which chip is under a thumb that rests at the right edge.
      for (final s in GxSmart.values) {
        report(
          'chip-${s.name} @$label',
          tester,
          find.byKey(ValueKey('smart-${s.name}')),
          sheet,
        );
      }
      // How much of the thing the sheet is for is actually on screen.
      final list = tester.getRect(find.byKey(const ValueKey('sheet-list')));
      var whole = 0;
      var part = 0;
      for (var i = 0; i < 30; i++) {
        final f = find.byKey(ValueKey('pl-p$i'));
        if (f.evaluate().isEmpty) continue;
        final r = tester.getRect(f);
        if (r.top >= list.top - 0.5 && r.bottom <= list.bottom + 0.5) {
          whole++;
        } else if (r.bottom > list.top && r.top < list.bottom) {
          part++;
        }
      }
      debugPrint(
        'FRAME rows-visible @$label: whole=$whole partial=$part '
        'listViewport=${list.top.toStringAsFixed(1)}..${list.bottom.toStringAsFixed(1)}',
      );
      report(
        'new-empty @$label',
        tester,
        find.byKey(const ValueKey('new-empty')),
        sheet,
      );
      // The title of the first row: the name is the thing a long name squeezes.
      final title = find.descendant(
        of: find.byKey(const ValueKey('pl-p0')),
        matching: find.byType(Text),
      );
      report('row-title @$label', tester, title, sheet);
      if (title.evaluate().isNotEmpty) {
        final t = tester.widgetList<Text>(title).first;
        debugPrint(
          'FRAME row-title-style @$label: maxLines=${t.maxLines} '
          'overflow=${t.overflow}',
        );
      }
      debugPrint('FRAME exception @$label: ${tester.takeException()}');
      if (dir.isNotEmpty) {
        await savePng(tester, key, '$dir/sheet_thirty_${label}_ar.png');
      }
    });
  }
}
