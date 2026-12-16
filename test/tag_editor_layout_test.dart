import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/tag_overrides.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

import 'package:path/path.dart' as p;

/// The tag editor is the tallest dialog in the app: six fields, a note and up
/// to three actions. On a small phone at large text it is the one place that
/// can run out of height, so it gets its own layout sweep - including with the
/// software keyboard open, which takes about half the viewport away.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  setUp(() => GxTagOverrides.instance = GxTagOverrides());
  tearDown(() => GxL10n.lang = GxLang.en);

  final cover = File('test/fixtures/cover.png').readAsBytesSync();
  final dir = Platform.environment['SHOTS_DIR'] ?? '';

  // MaterialApp installs its own MediaQuery from the view, so the text scale
  // and the keyboard inset have to be injected inside it - otherwise dialogs,
  // which the navigator builds, never see them.
  Widget host(Size size, double scale, Widget home, {double keyboard = 0}) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: size,
            textScaler: TextScaler.linear(scale),
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: child!,
        ),
        home: home,
      );

  Widget tree(GlobalKey key, Size size, double scale, double keyboard) =>
      RepaintBoundary(
        key: key,
        child: host(
          size,
          scale,
          PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(cover: cover),
          ),
          keyboard: keyboard,
        ),
      );

  Future<void> openEditor(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('Track actions')).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tags')));
    await tester.pumpAndSettle();
  }

  /// The dialog's own surface. The route wrapper has no box of its own, so
  /// measuring it returns the full screen and hides the bug we look for.
  Finder dialogPanel() => find
      .descendant(of: find.byType(Dialog), matching: find.byType(Material))
      .first;

  /// Bring [finder] on screen inside the dialog's scroll area.
  Future<bool> scrollIntoView(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    final r = tester.getRect(finder);
    final panel = tester.getRect(dialogPanel());
    return r.top >= panel.top - 0.5 && r.bottom <= panel.bottom + 0.5;
  }

  final cases = <String, (Size, double, bool, double)>{
    '280x700 x1.0 en': (const Size(280, 700), 1.0, false, 0),
    '280x700 x1.6 ar': (const Size(280, 700), 1.6, true, 0),
    '320x568 x1.0 en': (const Size(320, 568), 1.0, false, 0),
    '320x568 x1.6 en': (const Size(320, 568), 1.6, false, 0),
    '320x568 x1.6 ar': (const Size(320, 568), 1.6, true, 0),
    '420x820 x1.6 en': (const Size(420, 820), 1.6, false, 0),
    // Keyboard open: 320x568 minus a 260 px keyboard is a 308 px dialog box.
    '320x568 x1.0 en + keyboard': (const Size(320, 568), 1.0, false, 260),
    '320x568 x1.6 en + keyboard': (const Size(320, 568), 1.6, false, 260),
    '320x568 x1.6 ar + keyboard': (const Size(320, 568), 1.6, true, 260),
  };

  for (final entry in cases.entries) {
    final (size, scale, ar, keyboard) = entry.value;
    testWidgets('tag editor ${entry.key}', (tester) async {
      if (ar) GxL10n.lang = GxLang.ar;
      final key = GlobalKey();
      // The keyboard only appears once a field takes focus, so open the editor
      // first and raise the inset after - which is what a phone does.
      await tester.pumpWidget(tree(key, size, scale, 0));
      await openEditor(tester, size);
      if (keyboard > 0) {
        await tester.pumpWidget(tree(key, size, scale, keyboard));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);

      // The dialog itself must sit inside the space left by the keyboard.
      final usableBottom = size.height - keyboard;
      final r = tester.getRect(dialogPanel());
      expect(r.top, greaterThanOrEqualTo(-0.5));
      expect(r.bottom, lessThanOrEqualTo(usableBottom + 0.5));

      // The commit action is the part that strands the user if it goes below
      // the fold: it must be on screen without scrolling the dialog chrome.
      final save = find.byKey(const ValueKey('tag-save'));
      expect(save, findsOneWidget);
      final sr = tester.getRect(save);
      expect(sr.top, greaterThanOrEqualTo(-0.5));
      expect(sr.bottom, lessThanOrEqualTo(usableBottom + 0.5));

      // Every field is reachable by scrolling the dialog's content.
      expect(
        await scrollIntoView(tester, find.byKey(const ValueKey('tag-track'))),
        isTrue,
        reason: 'track number field never came on screen',
      );
      await tester.tap(find.byKey(const ValueKey('tag-track')));
      await tester.pumpAndSettle();

      if (dir.isNotEmpty && size == const Size(320, 568) && scale == 1.6) {
        await savePng(
          tester,
          key,
          p.join(dir, 'tag_editor_${ar ? 'ar' : 'en'}${keyboard > 0 ? '_kb' : ''}.png'),
        );
      }

      // And it still closes cleanly from the scrolled position.
      await tester.tap(save, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });
  }

  testWidgets('the track name stays on screen while the fields scroll', (
    tester,
  ) async {
    // The title says which track Save writes to, and it is the only line on
    // the surface that does. With the keyboard up the fields scroll; the title
    // used to scroll off with them, leaving a clipped field label where it had
    // been - the screenshot at 320x568 x1.6 Arabic shows exactly that.
    const size = Size(320, 568);
    const keyboard = 260.0;
    if (GxL10n.lang != GxLang.en) GxL10n.lang = GxLang.en;
    final key = GlobalKey();
    await tester.pumpWidget(tree(key, size, 1.6, 0));
    await openEditor(tester, size);
    await tester.pumpWidget(tree(key, size, 1.6, keyboard));
    await tester.pumpAndSettle();

    // Scroll to the last field, which is what the keyboard does on its own.
    await tester.ensureVisible(find.byKey(const ValueKey('tag-track')));
    await tester.pumpAndSettle();

    final title = find.byKey(const ValueKey('tag-dialog-title'));
    expect(title, findsOneWidget);
    final t = tester.getRect(title);
    final panel = tester.getRect(dialogPanel());
    expect(t.top, greaterThanOrEqualTo(panel.top - 0.5),
        reason: 'the title must not be scrolled off the top of the surface');
    expect(t.bottom, lessThanOrEqualTo(panel.bottom + 0.5),
        reason: 'the title must sit inside the surface');
    expect(t.bottom, lessThanOrEqualTo(size.height - keyboard + 0.5),
        reason: 'the title must be above the keyboard');
    // And it still names a track rather than a generic string.
    final named = (tester.widget<Text>(title)).data!;
    expect(named, startsWith(tr('Edit tags:')));
    expect(
      demoTracks(cover: cover).any((t) => named.contains(t.title)),
      isTrue,
      reason: 'the title names a track: $named',
    );
  });

  testWidgets('in Arabic the primary action sits left of the secondary one', (
    tester,
  ) async {
    GxL10n.lang = GxLang.ar;
    final key = GlobalKey();
    await tester.pumpWidget(tree(key, const Size(320, 568), 1.6, 0));
    await openEditor(tester, const Size(320, 568));
    final save = tester.getRect(find.byKey(const ValueKey('tag-save')));
    final cancel = tester.getRect(
      find.widgetWithText(TextButton, tr('Cancel')),
    );
    // Reading right to left, the eye reaches Cancel first and Save last, which
    // is where Material puts the primary action in RTL.
    expect(save.left, lessThan(cancel.left));
    expect(cancel.right, greaterThan(save.right));
  });

  testWidgets('the divider above the actions is visible as a line', (
    tester,
  ) async {
    await tester.pumpWidget(tree(GlobalKey(), const Size(320, 568), 1.6, 0));
    await openEditor(tester, const Size(320, 568));
    final divider = tester.widget<Divider>(find.byType(Divider).last);
    final colour = divider.color!;
    expect(
      contrastRatio(colour, modernPalette.panelBg),
      greaterThanOrEqualTo(3.3),
    );
  });

  testWidgets('tag editor offers reset only when the track has an edit', (
    tester,
  ) async {
    final tracks = demoTracks(cover: cover);
    GxTagOverrides.instance.set(
      tracks[1].path,
      const GxTagEdit(title: 'Renamed earlier'),
    );
    Widget page(double keyboard) => host(
      const Size(320, 568),
      1.6,
      PlayerPage(backend: FakeBackend(), persist: false, initialTracks: tracks),
      keyboard: keyboard,
    );
    await tester.pumpWidget(page(0));
    await openEditor(tester, const Size(320, 568));
    await tester.pumpWidget(page(260));
    await tester.pumpAndSettle();
    final reset = find.byKey(const ValueKey('tag-reset'));
    expect(reset, findsOneWidget);
    final rr = tester.getRect(reset);
    expect(rr.top, greaterThanOrEqualTo(-0.5));
    expect(rr.bottom, lessThanOrEqualTo(568 - 260 + 0.5));
  });
}
