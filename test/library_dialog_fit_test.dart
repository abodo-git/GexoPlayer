import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's all-missing dialog at a large text setting and at the medium
/// floor.
///
/// A playlist whose every track has gone opens a dialog that says so and offers
/// the two ways out. Its body is a sentence that wraps: at 2x on a 420 wide
/// window it is several lines, and the point of the dialog is that a person
/// reads the whole thing before choosing. A body that is clipped is a message
/// half-sent.
///
/// Threshold, named first: at each case the dialog's surface is inside the
/// window, every action is inside it, a drag to the end leaves the body's last
/// line inside it, nothing overflows, and the dialog drew at least two actions.
Future<void> openMissing(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
  }
  // A playlist whose only path is not in the library: every track is missing.
  // The dialog's title is the playlist's own name, so the name is the input that
  // can grow it. This one is long enough that the title, the sentence and the
  // actions together do not fit a 420x820 window at 2x unless the title is
  // capped - which is the defect this case found: with an uncapped title the
  // action row was drawn 3px below the dialog's own surface.
  lib.createPlaylist(
    'قائمة الأغاني الطويلة جداً التي لا تنتهي أبداً على الطريق السريع '
    'قائمة الأغاني الطويلة جداً التي لا تنتهي أبداً على الطريق السريع '
    'قائمة الأغاني الطويلة جداً التي لا تنتهي أبداً على الطريق السريع',
    paths: const ['/gone/nowhere.mp3'],
    id: 'p0',
  );
  // The scaler above the app: a dialog is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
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
  await tester.tap(find.textContaining('قائمة الأغاني').first);
  await tester.pumpAndSettle();
}

/// The remove-from-library dialog at 2x in Arabic: does the sentence fit, and do
/// the actions stay on the surface?
///
/// The same frame as the all-missing dialog, with different content: a title, a
/// three-sentence body that has to be read before choosing, and two actions. The
/// frame's promise is that the actions are the fixed part and the title is the
/// part that gives, so at 2x in Arabic - where the sentence wraps to many more
/// lines - the actions must still be inside the surface and the body must be
/// readable, not clipped.
///
/// Thresholds, named first, in every case: the dialog's surface is inside the
/// window, both actions are inside it, every line of the title and the body needs
/// no more height than the box it has, nothing overflows, and the dialog drew
/// both actions.
///
/// The surface is the Material the dialog draws, not the Dialog widget: that one
/// lays out across the whole window, so the first version of this check measured
/// the window and would have passed with the surface anywhere. Measured on the
/// Material: 298..522 at 420x820 1x, 156..665 at 2x, 201..620 at 2x in Arabic, and
/// 24..456 at 360x480 2x in Arabic. The body is 80 tall at 1x and 280 at 2x in
/// English, 246 at 2x in Arabic, 328 at the floor; nothing squeezed.
///
/// Plant: the body in a 100-tall box fires both 2x cases - "needs 280.0, has
/// 100.0" in English, "needs 246.0, has 100.0" in Arabic - and leaves the 1x case
/// green, because 80 fits in 100.
Future<void> openForget(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (final t in demoTracks()) {
    lib.entries[t.path] = GxEntry(t.path, t.title)
      ..artist = t.artist
      ..album = t.album
      ..durationMs = t.duration?.inMilliseconds;
  }
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: LibraryPage(
      library: lib,
      palette: modernPalette,
      onChanged: () {},
      onPlay: (t, s) async {},
      onAdd: (t) async {},
      onScan: () async => null,
    ),
  ));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(tr('Albums')));
  await tester.tap(find.text(tr('Albums')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tone Poems'));
  await tester.pumpAndSettle();
  await tester.longPress(find.text('Blue Hour'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('lib-forget')));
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
    testWidgets('the all-missing dialog fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text', (tester) async {
      await openMissing(tester, c.$1, c.$2);

      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final arrived = MediaQuery.textScalerOf(
        tester.element(surface),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the dialog: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final dialog = tester.getRect(surface);
      final body = find.descendant(
        of: find.byType(Dialog),
        matching: find.textContaining(tr('None of these tracks can be found')),
      );
      final actions = find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate(
            (w) => w is TextButton || w is OutlinedButton || w is FilledButton),
      );
      expect(body, findsOneWidget,
          reason: 'the dialog did not draw the sentence it exists for');

      // ignore: avoid_print
      print('missing dialog ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: dialog ${dialog.top.toStringAsFixed(0)}..'
          '${dialog.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          '${actions.evaluate().length} actions');

      expect(actions.evaluate().length, greaterThanOrEqualTo(2),
          reason: 'the dialog drew ${actions.evaluate().length} actions - it '
              'offers two ways out and a cancel');
      expect(dialog.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the dialog starts above the top of the window');
      expect(dialog.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the dialog ends ${dialog.bottom - window.bottom} px below the '
              'window');
      for (final e in actions.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.top, greaterThanOrEqualTo(dialog.top - 0.5),
            reason: 'an action starts above the dialog');
        expect(r.bottom, lessThanOrEqualTo(dialog.bottom + 0.5),
            reason: 'an action ends ${r.bottom - dialog.bottom} px below the '
                'dialog at ${c.$2}x');
        expect(r.left, greaterThanOrEqualTo(dialog.left - 0.5),
            reason: 'an action starts off the left of the dialog');
        expect(r.right, lessThanOrEqualTo(dialog.right + 0.5),
            reason: 'an action runs ${r.right - dialog.right} px off the right '
                'of the dialog at ${c.$2}x');
      }

      // The whole sentence has to be readable: drag the body to its end and the
      // last line has to be inside the dialog.
      for (var i = 0; i < 4; i++) {
        await tester.drag(
            find.descendant(
                of: find.byType(Dialog),
                matching: find.byType(SingleChildScrollView)).first,
            const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      final text = tester.getRect(body);
      // ignore: avoid_print
      print('after the drag: sentence ${text.top.toStringAsFixed(0)}..'
          '${text.bottom.toStringAsFixed(0)} in a dialog ending at '
          '${dialog.bottom.toStringAsFixed(0)}');
      expect(text.bottom, lessThanOrEqualTo(dialog.bottom + 0.5),
          reason: 'the sentence still ends ${text.bottom - dialog.bottom} px '
              'below the dialog after dragging it to the end, so its last line '
              'cannot be read at ${c.$2}x');
      expect(tester.takeException(), isNull,
          reason: 'the dialog overflowed at ${c.$2}x text');
    });
  }

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the remove-from-library dialog holds at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x in $lang',
        (tester) async {
      await openForget(tester, c.$1, c.$2, c.$3);

      // The Material the dialog draws, not the Dialog widget: that one lays out
      // across the whole window, so every check against it would be a check
      // against the window and would pass with the surface anywhere.
      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(surface, findsOneWidget, reason: 'the dialog never opened');
      final rect = tester.getRect(surface);
      final confirm = find.byKey(const ValueKey('lib-forget-confirm'));
      final cancel = find.widgetWithText(TextButton, tr('Cancel'));

      if (c.$3 == GxLang.ar) {
        expect(Directionality.of(tester.element(confirm)), TextDirection.rtl,
            reason: 'the dialog is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(of: surface, matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'the dialog came out in English');
      }

      final squeezed = <String>[];
      final lines = <String>[];
      for (final t in find
          .descendant(of: surface, matching: find.byType(Text))
          .evaluate()) {
        final w = t.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        lines.add(r.height.toStringAsFixed(0));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('remove dialog ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: surface ${rect.top.toStringAsFixed(0)}..'
          '${rect.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          '${lines.length} lines [${lines.join("/")}], overflow '
          '${overflow ?? "none"}');

      expect(confirm, findsOneWidget);
      expect(cancel, findsOneWidget);
      expect(rect.top, greaterThanOrEqualTo(-0.5),
          reason: 'the dialog starts above the window');
      expect(rect.bottom, lessThanOrEqualTo(c.$1.height + 0.5),
          reason: 'the dialog ends ${rect.bottom - c.$1.height} px below the '
              'window');
      for (final f in [confirm, cancel]) {
        final r = tester.getRect(f);
        expect(r.bottom, lessThanOrEqualTo(rect.bottom + 0.5),
            reason: 'an action is drawn below the dialog surface');
        expect(r.top, greaterThanOrEqualTo(rect.top - 0.5),
            reason: 'an action is drawn above the dialog surface');
      }
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
      expect(overflow, isNull, reason: 'the dialog overflowed at ${c.$2}x');
    });
  }
}
