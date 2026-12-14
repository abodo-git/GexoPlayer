import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The defects an Arabic frame review turned up, each pinned to the thing the
/// screen actually draws.
GxLibrary arabicLib({bool favorites = true, bool history = true}) {
  final l = GxLibrary();
  for (final t in demoTracks()) {
    l.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..genre = t.genre
      ..durationMs = t.duration?.inMilliseconds;
  }
  if (favorites) l.favorites.add('/demo/blue_hour.mp3');
  if (history) l.played('/demo/blue_hour.mp3');
  l.createPlaylist(
    'قائمة الصباح',
    paths: const ['/demo/blue_hour.mp3', '/demo/amber.flac'],
    id: 'pl-a',
  );
  return l;
}

void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pumpLib(WidgetTester tester, GxLibrary l) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LibraryPage(
          library: l,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onScan: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(tr(label)));
    await tester.tap(find.text(tr(label)));
    await tester.pumpAndSettle();
  }

  /// A selection handle is a 22x22 CustomPaint whose painter is Flutter's
  /// private handle painter. It is what painted the dot on the rename field.
  Finder selectionHandles() => find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString().contains('SelectionHandle'),
  );

  testWidgets('rename field: no selection handle, caret at the end', (
    tester,
  ) async {
    await pumpLib(tester, arabicLib());
    await openTab(tester, 'Playlists');
    await tester.tap(find.byTooltip(tr('Playlist actions')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Rename')));
    await tester.pumpAndSettle();

    expect(selectionHandles(), findsNothing);
    final ed = tester.widget<EditableText>(find.byType(EditableText));
    expect(ed.controller.text, 'قائمة الصباح');
    expect(ed.controller.selection.isCollapsed, isTrue);
    expect(ed.controller.selection.baseOffset, ed.controller.text.length);
    // Let the fade a handle would use finish, then check again: a handle that
    // appears late is still a dot on the underline.
    await tester.pump(const Duration(milliseconds: 400));
    expect(selectionHandles(), findsNothing);
  });

  testWidgets('genres and folders name their counts in Arabic', (tester) async {
    await pumpLib(tester, arabicLib());
    for (final tab in ['Genres', 'Folders']) {
      await openTab(tester, tab);
      expect(
        find.textContaining('tracks'),
        findsNothing,
        reason: '$tab: an English count survived the translation',
      );
      expect(find.text(trTracks(4)), findsWidgets, reason: '$tab: count');
    }
  });

  testWidgets('empty favorites and history speak Arabic', (tester) async {
    // The catalogue has to cover both, or the frame shows English.
    GxL10n.lang = GxLang.ar;
    expect(tr('No favorites yet.'), isNot('No favorites yet.'));
    expect(tr('Nothing played yet.'), isNot('Nothing played yet.'));

    await pumpLib(tester, arabicLib(favorites: false, history: false));
    await openTab(tester, 'Favorites');
    expect(find.text(tr('No favorites yet.')), findsOneWidget);
    expect(find.text('No favorites yet.'), findsNothing);
    await openTab(tester, 'Recent');
    expect(find.text(tr('Nothing played yet.')), findsOneWidget);
    expect(find.text('Nothing played yet.'), findsNothing);
  });

  testWidgets('forget confirm wears the error fill and reads in sentences', (
    tester,
  ) async {
    await pumpLib(tester, arabicLib());
    await openTab(tester, 'Albums');
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lib-forget')));
    await tester.pumpAndSettle();

    final confirm = find.byKey(const ValueKey('lib-forget-confirm'));
    final button = tester.widget<FilledButton>(confirm);
    final bg = button.style!.backgroundColor!.resolve({});
    expect(bg, modernPalette.dangerFill);
    // The safe way out stays plain, so the two do not read as equals.
    final cancel = tester.widget<TextButton>(find.widgetWithText(TextButton, tr('Cancel')));
    expect(cancel.style?.foregroundColor?.resolve({}), isNot(modernPalette.dangerFill));

    final body = tester
        .widgetList<Text>(find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(Text),
        ))
        .map((t) => t.data ?? '')
        .firstWhere((d) => d.contains('يُزال'));
    expect(body, contains('يمكن التراجع'));
    // The file is part of the promise: a person reading this must not have to
    // wonder whether the track is being deleted from disk.
    expect(body, contains('القرص'), reason: 'it says the file stays on disk');
    expect('.'.allMatches(body).length, 3, reason: 'three complete sentences');
  });

  testWidgets('the header names the theme in Arabic, like the sheet does', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The header carries the palette's name; it used to carry the palette's
    // internal English name, so the app introduced itself in Arabic and then
    // said "Modern".
    expect(find.text(tr('Modern')), findsOneWidget);
    expect(find.text('Modern'), findsNothing);
  });

  testWidgets('the chosen accent shows a check on its own colour', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
          initialLibrary: arabicLib(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Appearance')));
    await tester.pumpAndSettle();

    // Theme chips are named in Arabic, not in the palette's internal English.
    expect(find.text(tr('Modern')), findsOneWidget);
    expect(find.text('Modern'), findsNothing);

    final swatch = ValueKey('accent-${accentChoices.first}');
    expect(
      find.descendant(of: find.byKey(swatch), matching: find.byIcon(Icons.check)),
      findsNothing,
    );
    await tester.tap(find.byKey(swatch));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(swatch), matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );

    // A check on a pale swatch has to be the dark tone, or it disappears.
    final pale = Color(accentChoices[4]);
    expect(
      contrastRatio(GxPalette.onColor(pale), pale),
      greaterThanOrEqualTo(4.5),
    );
  });
}
