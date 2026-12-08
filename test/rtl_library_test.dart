import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The library is a pushed route, so it has to establish the reading direction
/// itself. When it did not, Arabic laid out left to right: the tab strip ran
/// backwards and the overflow chevron pointed into the wall.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));

  Future<void> pumpLib(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          library: GxLibrary(),
          palette: modernPalette,
          coverLoader: (path) async => null,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
          onScan: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Arabic reads from the right: first tab, chevron, button icon', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    await pumpLib(tester);

    // The hamza is part of the word, not decoration: at 13 px the tab's أ
    // nearly loses it and the label reads "البومات".
    expect(find.text('ألبومات'), findsOneWidget);

    // The first tab sits at the right edge and the second is to its left.
    final first = tester.getRect(find.text('ألبومات'));
    final second = tester.getRect(find.text('فنانين'));
    expect(first.right, greaterThan(320 - 24));
    expect(first.left, greaterThan(second.left));

    // The strip overflows, so the affordance is on screen: at the left edge,
    // pointing left, at the tabs it is hiding.
    expect(find.byKey(const ValueKey('lib-tabs-next')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('lib-tabs-next'))).left,
      lessThan(16),
    );
    // chevron_right is the LTR arrow; under RTL the framework mirrors the
    // glyph, so this one icon paints pointing left at the hidden tabs. Naming
    // the left chevron for Arabic mirrored it twice and the arrow ended up
    // pointing away from the tabs it offers.
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    // Mirroring is layout, not a constant, so assert the glyph really is laid
    // out right to left.
    expect(
      tester
          .widget<RichText>(
            find.descendant(
              of: find.byIcon(Icons.chevron_right),
              matching: find.byType(RichText),
            ),
          )
          .textDirection,
      TextDirection.rtl,
    );

    // A leading icon leads from the right in Arabic.
    final icon = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('empty-scan')),
        matching: find.byIcon(Icons.create_new_folder),
      ),
    );
    final label = tester.getRect(find.text('إضافة مجلد'));
    expect(icon.center.dx, greaterThan(label.center.dx));
  });

  testWidgets('English still reads from the left', (tester) async {
    GxL10n.lang = GxLang.en;
    await pumpLib(tester);

    final first = tester.getRect(find.text('Albums'));
    final second = tester.getRect(find.text('Artists'));
    expect(first.left, lessThan(24));
    expect(first.left, lessThan(second.left));
    expect(
      tester.getRect(find.byKey(const ValueKey('lib-tabs-next'))).right,
      greaterThan(320 - 16),
    );
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    final icon = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('empty-scan')),
        matching: find.byIcon(Icons.create_new_folder),
      ),
    );
    final label = tester.getRect(find.text('Add folder'));
    expect(icon.center.dx, lessThan(label.center.dx));
  });
}
