import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

GxLibrary lib() {
  final l = GxLibrary();
  final cover = File('test/fixtures/cover.png').readAsBytesSync();
  for (final t in demoTracks(cover: cover)) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album;
  }
  l.favorites.add('/demo/blue_hour.mp3');
  l.createPlaylist('قائمة الصباح', paths: const ['/demo/blue_hour.mp3'], id: 'pl-a');
  return l;
}

void main() {
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pump(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: lib(),
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onScan: () async => 'Scanning',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  IconData moreIcon(WidgetTester tester) {
    final button = tester.widget<IconButton>(
      find.byKey(const ValueKey('lib-tabs-next')),
    );
    return (button.icon as Icon).icon!;
  }

  testWidgets('the tabs chevron leans at the edge that hides tabs', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    expect(GxL10n.rtl, isTrue);
    // 420 with seven Arabic tabs leaves tabs past the left edge, which is
    // where the strip shows the button.
    await pump(tester, 420);
    expect(find.byKey(const ValueKey('lib-tabs-more')), findsOneWidget);
    // chevron_right mirrors under RTL, so in Arabic it paints pointing left,
    // at the hidden tabs. The test pins the choice because the mirroring is
    // what makes it correct: swapping in chevron_left here flipped the arrow
    // away from the tabs it offers.
    expect(moreIcon(tester), Icons.chevron_right);

    GxL10n.lang = GxLang.en;
    await pump(tester, 420);
    expect(moreIcon(tester), Icons.chevron_right);
  });
}
