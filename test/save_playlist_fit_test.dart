import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The save-playlist dialog with the keyboard up, at the floor.
///
/// It is the last text-entry surface in the app without a keyboard case, and it
/// is opened from the playlists menu with its name field autofocused - so the
/// keyboard is up the moment it appears, on the smallest window the app allows.
///
/// Threshold, named first: at each case the dialog's surface is inside the
/// window, the name field and both actions are inside that surface and above the
/// keyboard, the field holds the focus the autofocus asks for, nothing overflows,
/// and the dialog drew all three.
///
/// Measured at 360x480 at 2x: with a 200 tall keyboard the surface is 22..258,
/// the field 111..175, Cancel and Save 200..248, and the keyboard starts at 280 -
/// the whole dialog above it, in both languages. With a 280 tall keyboard it is
/// 8..192 with the actions at 134..182, still above the keyboard at 200.
///
/// Nothing found, and it is a statement of the good state rather than a trap
/// against a fault I can name: the frame tightens its insets for the keyboard and
/// its body scrolls, which is exactly the behaviour the tag editor's own sweep
/// established. The tag editor was swept at the same time for a taller keyboard
/// than the 200 these cases use - at 280 and 320 tall its surface is 8..192 and
/// 8..152 with the actions pinned inside it - and nothing was found there either.
///
/// Plant: autofocus set to false on the name field, and every case fails with
/// "the name field did not take focus".
Future<void> openSave(WidgetTester tester, Size size, double scale, GxLang lang,
    {double keyboard = 0}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(scale),
        viewInsets: EdgeInsets.only(bottom: keyboard)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync()),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
  await tester.pumpAndSettle();
  final item = find.byKey(const ValueKey('plmenu-save'));
  expect(item, findsOneWidget,
      reason: 'the playlists menu drew no Save current playlist item');
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang, double)>[
    (const Size(360, 480), 2.0, GxLang.en, 200.0),
    (const Size(360, 480), 2.0, GxLang.ar, 200.0),
    (const Size(360, 480), 2.0, GxLang.en, 280.0),
    (const Size(360, 480), 1.0, GxLang.en, 200.0),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the save-playlist dialog stays above the keyboard at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x text in $lang '
        'with a ${c.$4.toInt()} tall keyboard', (tester) async {
      await openSave(tester, c.$1, c.$2, c.$3, keyboard: c.$4);
      expect(tester.takeException(), isNull,
          reason: 'the save-playlist dialog overflowed with the keyboard up at '
              '${c.$2}x');

      final top = c.$1.height - c.$4;
      final surface = tester.getRect(find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first);
      final field = find.byType(TextField);
      final save = find.widgetWithText(FilledButton, tr('Save'));
      final cancel = find.widgetWithText(TextButton, tr('Cancel'));
      expect(field, findsOneWidget, reason: 'the dialog drew no name field');
      expect(save, findsOneWidget, reason: 'the dialog drew no Save button');
      expect(cancel, findsOneWidget, reason: 'the dialog drew no Cancel button');
      final fieldRect = tester.getRect(field);
      final saveRect = tester.getRect(save);
      final cancelRect = tester.getRect(cancel);
      // ignore: avoid_print
      print('save playlist with a ${c.$4.toInt()} tall keyboard at ${c.$2}x '
          '$lang: keyboard from ${top.toStringAsFixed(0)}, dialog '
          '${surface.top.toStringAsFixed(0)}..${surface.bottom.toStringAsFixed(0)}, '
          'field ${fieldRect.top.toStringAsFixed(0)}..'
          '${fieldRect.bottom.toStringAsFixed(0)}, cancel '
          '${cancelRect.top.toStringAsFixed(0)}..'
          '${cancelRect.bottom.toStringAsFixed(0)}, save '
          '${saveRect.top.toStringAsFixed(0)}..${saveRect.bottom.toStringAsFixed(0)}');

      expect(surface.top, greaterThanOrEqualTo(0.0),
          reason: 'the dialog starts ${surface.top} px above the window');
      expect(surface.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the dialog ends ${surface.bottom - top} px behind the '
              'keyboard');
      for (final (name, r) in [
        ('the name field', fieldRect),
        ('Cancel', cancelRect),
        ('Save', saveRect),
      ]) {
        expect(r.bottom, lessThanOrEqualTo(top + 0.5),
            reason: '$name is ${r.bottom - top} px behind the keyboard at '
                '${c.$2}x $lang');
        expect(r.top, greaterThanOrEqualTo(surface.top - 0.5),
            reason: '$name starts above the dialog');
        expect(r.left, greaterThanOrEqualTo(surface.left - 0.5),
            reason: '$name starts off the left of the dialog');
        expect(r.right, lessThanOrEqualTo(surface.right + 0.5),
            reason: '$name runs ${r.right - surface.right} px off the right of '
                'the dialog');
      }

      // Autofocus: the keyboard this case simulates is the one the field asked
      // for, so the field has to be the thing that holds focus.
      final editable = tester.state<EditableTextState>(
          find.descendant(of: field, matching: find.byType(EditableText)));
      expect(editable.widget.focusNode.hasFocus, isTrue,
          reason: 'the name field did not take focus, so the keyboard this case '
              'puts on screen is not the one the dialog asked for');
    });
  }
}
