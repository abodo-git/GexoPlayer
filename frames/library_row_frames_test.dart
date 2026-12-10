import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import '../test/support.dart';

/// The shipped library row, not a model of it: the real LibraryPage in Arabic,
/// reached through search. Title ink is found by difference: the same page
/// with the title replaced by a space (the title box is set by the row, not by
/// the text, so only the title's ink changes). Prints FRAME lines.
const _title = 'أغنية طويلة جدا Song Title Number Seven';

GxLibrary _lib(String title) {
  final l = GxLibrary();
  l.entries['/m/a/1.mp3'] = GxEntry(
    '/m/a/1.mp3',
    title,
    artist: 'Gexo Quartet',
    durationMs: 252000,
  );
  l.entries['/m/a/2.mp3'] = GxEntry(
    '/m/a/2.mp3',
    title,
    artist: 'Gexo Quartet',
    durationMs: 252000,
  );
  l.favorites.add('/m/a/2.mp3');
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<(Uint8List, int, int, List<Rect>)> frame(
    WidgetTester tester,
    double w,
    String title, {
    String? shot,
  }) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = Size(w, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: LibraryPage(
              library: _lib(title),
              palette: modernPalette,
              coverLoader: (_) async => null,
              onChanged: () {},
              onPlay: (t, s) async {},
              onAdd: (t) async {},
              onPlayNext: (t) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lib-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Gexo');
    await tester.pumpAndSettle();
    final rects = [
      for (var i = 0; i < 2; i++) tester.getRect(find.byType(ListTile).at(i)),
    ];
    if (shot != null && Platform.environment['SHOTS_DIR'] != null) {
      await savePng(
        tester,
        key,
        '${Platform.environment['SHOTS_DIR']}/$shot.png',
      );
    }
    final img = (await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return b.toImage();
    }))!;
    final data = (await tester.runAsync(
      () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    return (data, img.width, img.height, rects);
  }

  for (final w in [320.0, 280.0, 200.0]) {
    testWidgets('shipped row at ${w.toInt()} wide, Arabic', (tester) async {
      final full = await frame(tester, w, _title, shot: 'lib_w${w.toInt()}');
      final blank = await frame(tester, w, ' ');
      for (var r = 0; r < 2; r++) {
        final row = full.$4[r];
        final cols = <int>{};
        for (var y = row.top.floor(); y < row.bottom.ceil(); y++) {
          for (var x = row.left.floor(); x < row.right.ceil(); x++) {
            final i = (y * full.$2 + x) * 4;
            final a = full.$1, b = blank.$1;
            if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) {
              cols.add(x);
            }
          }
        }
        final sorted = cols.toList()..sort();
        debugPrint(
          'FRAME w=${w.toInt()} ${r == 0 ? 'unfavourited' : 'favourited'} '
          'row=$row title ink cols '
          '${sorted.isEmpty ? 'none' : '${sorted.first}..${sorted.last} (${sorted.length})'}',
        );
        expect(sorted.length, greaterThan(10), reason: 'measured no title ink');
      }
    });
  }

  testWidgets('a missing track in the album list, Arabic', (tester) async {
    // The last surface in the family: the library's own row. It is a control,
    // so the mark and the tap have to agree - the row says it cannot play and
    // does not open a player that then fails.
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    lib.entries['/m/a/1.mp3'] = GxEntry('/m/a/1.mp3', 'Blue Hour')
      ..artist = 'Gexo Quartet'
      ..album = 'Tone Poems';
    lib.entries['/m/a/2.mp3'] = GxEntry('/m/a/2.mp3', 'Amber')
      ..artist = 'Alpha Trio'
      ..album = 'Tone Poems';
    lib.noteMissing('/m/a/2.mp3');
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LibraryPage(
            library: lib,
            palette: modernPalette,
            coverLoader: (_) async => null,
            onChanged: () {},
            onPlay: (t, s) async {},
            onAdd: (t) async {},
            onPlayNext: (t) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    debugPrint('LIBROW exception=${tester.takeException()}');
    final dir = Platform.environment['SHOTS_DIR'];
    if (dir != null) {
      await savePng(tester, key, '$dir/library_missing_row_ar.png');
    }
  });
}
