import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// A row that leads with an icon and then says something keeps the two together
/// in Arabic as well as English.
///
/// The rule exists because the failure is invisible in English and only shows
/// when the row is rebuilt: a header written from scratch can put the label at
/// the leading edge and leave the icon at the far end, and nothing in a review
/// of the English screen shows it. Measured on the up-next sheet: icon
/// 361..377 and label 277..355 of 393 in Arabic, mirrored from 16..32 and
/// 38..90 in English - six pixels apart in both.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  /// Every Row in the tree whose first real child is an Icon and whose next
  /// real child is a Text, with the horizontal gap between them.
  List<String> splitRows(WidgetTester tester, Finder within) {
    final out = <String>[];
    for (final element in find.descendant(of: within, matching: find.byType(Row)).evaluate()) {
      final children = <Element>[];
      element.visitChildren(children.add);
      // Skip the sized boxes that are only spacing.
      final real = children
          .where((e) => e.widget is! SizedBox)
          .toList();
      if (real.length < 2) continue;
      if (real.first.widget is! Icon) continue;
      // The next Text anywhere after the icon, so a Spacer between the two -
      // the shape of the defect this rule is for - is caught rather than
      // skipped by a consecutive-children check.
      Element? labelElement;
      for (final e in real.skip(1)) {
        if (e.widget is Text) {
          labelElement = e;
          break;
        }
      }
      if (labelElement == null) continue;
      final icon = tester.getRect(find.byWidget(real.first.widget));
      final text = tester.getRect(find.byWidget(labelElement.widget));
      final gap = GxL10n.rtl ? text.right - icon.left : icon.right - text.left;
      final label = (labelElement.widget as Text).data ?? '';
      if (gap.abs() > 8) {
        out.add('"$label": icon ${icon.left.toStringAsFixed(1)}..'
            '${icon.right.toStringAsFixed(1)} text ${text.left.toStringAsFixed(1)}'
            '..${text.right.toStringAsFixed(1)} gap=${gap.toStringAsFixed(1)}');
      }
    }
    return out;
  }

  testWidgets('the check fails on a row that is split', (tester) async {
    // The plant: the same icon-then-label shape with a Spacer between them, the
    // way a header rebuilt from scratch comes out. If this passed, the check
    // above would prove nothing.
    for (final lang in [GxLang.en, GxLang.ar]) {
      GxL10n.lang = lang;
      await pumpFresh(
        tester,
        Directionality(
          textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 393,
                child: Row(
                  children: [
                    Icon(Icons.queue_music, size: 16),
                    Spacer(),
                    Text('Up next'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      // The Scaffold, not the Row: find.descendant excludes the finder's own
      // widget, so searching inside the row would find nothing at all.
      final splits = splitRows(tester, find.byType(Scaffold));
      debugPrint('INK icon-label plant @${lang.name}: splits=${splits.length}');
      expect(splits, hasLength(1), reason: 'a planted split must be caught');
    }
  });

  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('icon-then-label rows stay together, ${lang.name}', (
      tester,
    ) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final cover = await tester.runAsync(
        () async => File('test/fixtures/cover.png').readAsBytesSync(),
      );
      final engine = AudioEngine(
        backend: FakeBackend(),
        onChanged: () {},
        checkFiles: false,
      );
      final tracks = demoTracks(cover: cover);
      engine.playlist.add(tracks);
      await pumpFresh(
        tester,
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: NowPlayingPage(
            engine: engine,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 5)),
            duration: ValueNotifier(const Duration(minutes: 3)),
            palette: modernPalette,
            lyricsLoader: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = splitRows(tester, find.byType(NowPlayingPage));
      debugPrint('INK icon-label @${lang.name} page: splits=${page.length}');
      expect(page, isEmpty, reason: 'the page splits an icon from its label:\n'
          '${page.join('\n')}');

      await tester.tap(find.byKey(const ValueKey('np-up-next')));
      await tester.pumpAndSettle();
      final sheet = splitRows(tester, find.byType(SafeArea).last);
      debugPrint('INK icon-label @${lang.name} sheet: splits=${sheet.length}');
      expect(sheet, isEmpty, reason: 'the sheet splits an icon from its label:\n'
          '${sheet.join('\n')}');
    });
  }
}
