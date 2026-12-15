import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// The colour a piece of text is actually painted with.
Color? painted(WidgetTester tester, Finder f) =>
    tester.renderObject<RenderParagraph>(f).text.style?.color;

void expectReadable(Color? fg, Color bg, String what) {
  expect(fg, isNotNull, reason: '$what has no resolved colour');
  final ratio = contrastRatio(fg!, bg);
  expect(
    ratio,
    greaterThanOrEqualTo(4.5),
    reason: '$what: $fg on $bg is ${ratio.toStringAsFixed(2)}:1, needs 4.5:1',
  );
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('transport buttons and sliders are labelled for screen readers', (
    tester,
  ) async {
    final h = tester.ensureSemantics();
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The tree is read from the page's own semantics node. The pipeline owner
    // that holds it is not the root one - rootPipelineOwner.semanticsOwner is
    // null in a widget test - which is why the accessor that assumed a single
    // owner is deprecated.
    // semantics: subtree root - the whole page's tree is printed, not one
    // control's node.
    final tree = tester.getSemantics(find.byType(PlayerPage)).toStringDeep();
    for (final label in ['Next', 'Previous', 'Mini player']) {
      expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
    }
    // Equalizer and Appearance live in the overflow menu on narrow windows.
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(tree, contains('Position unknown'));
    expect(tree, isNot(contains('Position 0:00')));
    expect(tree, contains('Volume 80%'));
    h.dispose();
  });

  for (final language in [GxLang.en, GxLang.ar]) {
    testWidgets(
      'the sleep button stays actionable before and after starting the timer (${language.name})',
      (tester) async {
        final original = GxL10n.lang;
        GxL10n.lang = language;
        addTearDown(() => GxL10n.lang = original);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: PlayerPage(backend: FakeBackend(), persist: false),
            ),
          );
          await tester.pumpAndSettle();

          SemanticsNode sleepButton() => semanticsSaying(
            tester,
            (data) => data.label == tr('Sleep'),
            what: 'the sleep timer button',
          );
          Future<void> openViaSemantics() async {
            final sleep = sleepButton();
            expect(
              sleep.getSemanticsData().hasAction(SemanticsAction.tap),
              isTrue,
            );
            semanticsOwnerOf(tester)
                .performAction(sleep.id, SemanticsAction.tap);
            await tester.pumpAndSettle();
          }

          expect(sleepButton().getSemanticsData().value, isEmpty);
          await openViaSemantics();
          final fiveMinutes = find.text(
            tr('Stop after {} min').replaceFirst('{}', '5'),
          );
          expect(fiveMinutes, findsOneWidget);
          await tester.tap(fiveMinutes);
          await tester.pumpAndSettle();
          final activeValue = sleepButton().getSemanticsData().value;
          final prefix = language == GxLang.ar
              ? 'الوقت المتبقي: '
              : 'Time remaining: ';
          expect(activeValue, startsWith(prefix));
          expect(
            activeValue.substring(prefix.length),
            matches(r'^(5:00|4:59)$'),
          );
          await tester.pump(const Duration(seconds: 2));
          expect(sleepButton().getSemanticsData().value, '${prefix}4:57');

          await openViaSemantics();
          await tester.tap(find.text(tr('Cancel sleep timer')));
          await tester.pumpAndSettle();
          expect(sleepButton().getSemanticsData().value, isEmpty);
        } finally {
          handle.dispose();
        }
      },
    );
  }

  test('every palette keeps text readable on its own surfaces', () {
    final palettes = [
      classicPalette,
      modernPalette,
      oceanPalette,
      sunsetPalette,
      forestPalette,
      lightPalette,
    ];
    for (final base in palettes) {
      final variants = [
        base,
        for (final c in accentChoices) base.withAccent(Color(c)),
      ];
      for (final p in variants) {
        final tag = '${p.name} accent ${p.accent.toARGB32().toRadixString(16)}';
        for (final bg in [p.windowBg, p.panelBg]) {
          expectReadable(p.text, bg, '$tag body text');
          expectReadable(p.accentText, bg, '$tag accent text');
          expectReadable(p.dangerText, bg, '$tag destructive action');
          expectReadable(
            p.material().colorScheme.primary,
            bg,
            '$tag theme primary (text buttons, tab labels)',
          );
        }
        // A snackbar action does not inherit the palette's accent by default
        // (it resolved to black at 1.25:1 once), so the theme's own toast
        // colours are checked here for every palette rather than per widget.
        final snack = p.material().snackBarTheme;
        expect(snack.backgroundColor, isNotNull, reason: '$tag toast surface');
        expectReadable(
          snack.actionTextColor ?? snack.backgroundColor!,
          snack.backgroundColor!,
          '$tag toast action',
        );
        expectReadable(
          snack.contentTextStyle?.color ?? snack.backgroundColor!,
          snack.backgroundColor!,
          '$tag toast text',
        );
        // A dialog's hairline is a non-text boundary: 3:1 is the WCAG floor,
        // and it is the light theme that sits closest to it.
        expect(
          contrastRatio(p.dialogDivider, p.panelBg),
          greaterThanOrEqualTo(3.3),
          reason: '$tag dialog hairline is not perceptible',
        );
        expectReadable(p.onAccent, p.accent, '$tag text on a filled accent');
        expectReadable(
          p.onAccentText,
          p.accentText,
          '$tag text on the readable accent fill',
        );
        expectReadable(p.playlistText, p.playlistBg, '$tag playlist text');
        expectReadable(
          p.playlistSelectedText,
          p.playlistSelectedBg,
          '$tag selected row',
        );
        expectReadable(p.lcdText, p.lcdBg, '$tag LCD readout');
      }
    }
  });

  testWidgets('library tab strip and sheet buttons meet contrast', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    for (final n in ['Blue Hour', 'Amber']) {
      lib.entries['/m/a/$n.mp3'] = GxEntry(
        '/m/a/$n.mp3',
        n,
        artist: 'Gexo',
        album: 'Tone Poems',
      );
    }
    // The real app hosts pages under a plain dark MaterialApp theme, so the
    // page has to carry its own readable tones.
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Selected tab label against the app bar it sits on.
    expectReadable(
      painted(tester, find.text('Albums').first),
      modernPalette.panelBg,
      'selected tab label',
    );
    expectReadable(
      painted(tester, find.text('Artists').first),
      modernPalette.panelBg,
      'unselected tab label',
    );

    // Selection bar inside the album sheet.
    await tester.tap(find.text('Tone Poems'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    final surface = sheet.backgroundColor ?? modernPalette.windowBg;
    // Filled buttons keep the saturated fill, so their label is measured
    // against the colour the button is actually painted with.
    final fill = tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(FilledButton).first,
                matching: find.byType(Material),
              )
              .first,
        )
        .color!;
    expectReadable(painted(tester, find.text('Play all')), fill, 'Play all');

    await tester.longPress(find.text('Blue Hour'));
    await tester.pumpAndSettle();
    expect(find.text('Selected: 1'), findsOneWidget);
    for (final label in [
      'Play next',
      'Add to playlist',
      'Add to queue',
      'Done',
    ]) {
      expectReadable(painted(tester, find.text(label)), surface, label);
    }
    expectReadable(painted(tester, find.text('Selected: 1')), surface, 'count');
    expectReadable(painted(tester, find.text('Blue Hour')), surface, 'row');
  });
}
