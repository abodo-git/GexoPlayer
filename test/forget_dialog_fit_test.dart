import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The remove-from-library dialog at a large text setting and at the floor.
///
/// The dialog exists to say what happens before it happens: the track leaves the
/// library, a playlist that contains it keeps the row and shows it missing, the
/// file stays on disk, and it can be undone. That is one long sentence, and at
/// 2x in a short window it is several times taller than the space it has - so
/// the sentence being readable to its last line is the property, not the dialog
/// merely opening.
///
/// Threshold, named first: at each case the dialog's surface is inside the
/// window, every action is inside that surface, a drag to the end leaves the
/// whole sentence inside it, nothing overflows, and the dialog drew its confirm
/// action.
///
/// The reach step is a guard here, not a live constraint, and the plant says so:
/// disabling the frame's scroll changes nothing at any of these sizes, in either
/// language, because the sentence fits - 280 tall in English and 246 in Arabic,
/// in dialogs of 509 and 419. The guarantee that holds whatever the content is
/// belongs to test/dialog_frame_fit_test.dart, which hands the frame a thousand
/// characters; this file is the real-data check on the surface that started it.
///
/// The last case is Arabic, this app's primary locale, because a dialog that only
/// fits in English is not a dialog that fits.
GxLibrary demoLib() {
  final l = GxLibrary();
  l.entries['/m/a/1.mp3'] = GxEntry('/m/a/1.mp3', 'Blue Hour',
      artist: 'Gexo Quartet', album: 'Tone Poems', trackNumber: 1)
    ..durationMs = 221000;
  return l;
}

Future<void> openDialog(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  // The scaler above the app: the dialog is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LibraryPage(
        library: demoLib(),
        palette: modernPalette,
        onChanged: () {},
        onPlay: (t, s) async {},
        onAdd: (t) async {},
        onPlayNext: (t) async {},
      ),
    ),
  ));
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

  // The last case is Arabic, which is this app's primary locale: the same
  // sentence is a different length there, and a dialog that only fits in English
  // is not a dialog that fits.
  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.ar),
  ]) {
    testWidgets('the remove dialog fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text, ${c.$3.name}', (tester) async {
      await openDialog(tester, c.$1, c.$2, c.$3);

      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final arrived = MediaQuery.textScalerOf(tester.element(surface)).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the dialog: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final dialog = tester.getRect(surface);
      final body = find.descendant(
        of: find.byType(Dialog),
        matching: find.text(tr(
            'The track leaves the library, but a playlist that contains it '
            'keeps the row and shows it as missing. The file stays on disk. '
            'You can undo this.')),
      );
      final actions = find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate(
            (w) => w is TextButton || w is OutlinedButton || w is FilledButton),
      );
      expect(body, findsOneWidget,
          reason: 'the dialog did not draw the sentence it exists for');
      // ignore: avoid_print
      print('forget dialog ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: dialog ${dialog.top.toStringAsFixed(0)}..'
          '${dialog.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          '${actions.evaluate().length} actions');

      expect(actions.evaluate(), isNotEmpty,
          reason: 'the dialog drew no action');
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

      // The sentence has to be readable to its last line.
      for (var i = 0; i < 6; i++) {
        await tester.drag(
            find.descendant(
                of: find.byType(Dialog),
                matching: find.byType(SingleChildScrollView)).first,
            const Offset(0, -250));
        await tester.pumpAndSettle();
      }
      final text = tester.getRect(body);
      // ignore: avoid_print
      print('after the drag: sentence ${text.top.toStringAsFixed(0)}..'
          '${text.bottom.toStringAsFixed(0)} in a dialog ending at '
          '${dialog.bottom.toStringAsFixed(0)}');
      expect(text.top, greaterThanOrEqualTo(dialog.top - 0.5),
          reason: 'the sentence starts above the dialog after the drag');
      expect(text.bottom, lessThanOrEqualTo(dialog.bottom + 0.5),
          reason: 'the sentence still ends ${text.bottom - dialog.bottom} px '
              'below the dialog after dragging to the end, so its last line '
              'cannot be read at ${c.$2}x');
      expect(tester.takeException(), isNull,
          reason: 'the dialog overflowed at ${c.$2}x text');
    });
  }
}
