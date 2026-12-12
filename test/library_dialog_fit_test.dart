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
}
