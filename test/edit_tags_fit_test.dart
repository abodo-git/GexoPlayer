import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The edit-tags dialog at a large text setting and at the window's floor.
///
/// Six fields and three actions, in a dialog whose body scrolls and whose
/// actions are pinned. test/text_scale_test.dart measures the fields left and
/// right at 2x on a roomy window; this measures whether the dialog is inside the
/// window at all, whether the actions stay inside it, and whether the last field
/// can be reached when the body has to scroll - which is what happens at the
/// floor with 2x text, where six 96 tall fields do not fit in 480.
///
/// Threshold, named first: at each case the dialog's frame is inside the window,
/// every field and action is horizontally inside the dialog, every action is
/// vertically inside it, a drag to the end brings the last field inside it,
/// nothing overflows, and the count of fields measured is above zero.
///
/// The smallest case is 420x600, which is the medium layout's own floor, not the
/// 360x480 window floor. At 360x480 the page is the mini layout - a short strip
/// with no queue - so there is no track row to open this dialog from; the
/// dialog is measured in the smallest window where it exists at all.
/// Added with the Arabic cases: every line in the dialog needs no more height than
/// the box it has, and the dialog has to come out in the page's direction with its
/// labels in Arabic. The field labels are the part that grows: a dense TextField
/// follows its own text, so its box grows with it, but the label inside it does
/// not have a box of its own to grow into.
///
/// Measured: ten lines in the dialog at every case, nothing squeezed. The dialog
/// itself is 158..662 at 420x820 1x and 24..796 at 2x - it takes nearly the whole
/// window at 2x, which is why the body has to scroll there.
///
/// Plant: the dialog's title in a 40-tall box fires every 2x case - "Edit tags
/// needs 57.0, has 40.0" - and leaves the 1x case green, because 29 fits in 40.
///
/// Then the floor, 360x480 at 2x in both languages: the dialog lands at 24..456 of
/// the 480-tall window with six fields and two actions, all inside it. This case is
/// also what found the queue's own floor defect: at 2x it could not open the dialog
/// at all, because the queue below the strip drew no row and the track actions
/// button it taps did not exist. The helper now scrolls the queue to the row first,
/// the way a person would, and fails with "the track actions button is not
/// reachable" if it cannot be found.
Future<void> openDialog(WidgetTester tester, Size size, double scale,
    GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  // The scaler above the app: a dialog is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(
          cover: File('test/fixtures/cover.png').readAsBytesSync(),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  // At the floor the queue's rows can be below the fold, and a lazy list does not
  // build a row it has not reached: the way into the dialog is found the way a
  // person finds it, by scrolling the queue, before it can be tapped.
  // The first row's button, not the second: at the floor only one row is built,
  // and asking for the second one made this helper fail for a reason that had
  // nothing to do with the dialog.
  final actions = find.byKey(const ValueKey('track-actions-0'));
  for (var i = 0; i < 8 && actions.evaluate().isEmpty; i++) {
    await tester.drag(find.byKey(const ValueKey('queue-body')),
        const Offset(0, -160));
    await tester.pumpAndSettle();
  }
  expect(actions, findsOneWidget,
      reason: 'the track actions button is not reachable at '
          '${size.width.toInt()}x${size.height.toInt()} at ${scale}x '
          '${lang.name}');
  await tester.tap(actions);
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Edit tags')).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(420, 600), 2.0, GxLang.ar),
    // The floor. A dialog on a 480-tall window has 400 to work with at 2x, and
    // the actions are pinned below a body that then has to scroll.
    (const Size(360, 480), 2.0, GxLang.en),
    (const Size(360, 480), 2.0, GxLang.ar),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the edit-tags dialog fits at ${c.$1.width.toInt()}x'
        '${c.$1.height.toInt()} at ${c.$2}x text in $lang', (tester) async {
      await openDialog(tester, c.$1, c.$2, c.$3);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(Dialog)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the dialog: $arrived for a '
              '10px unit');

      // The title names the track this dialog will write to. Nothing else on
      // screen does: the fields hold its values and the save goes to the track
      // captured when the dialog opened, so the name is the answer to "which
      // file am I about to edit".
      final titleText = tester.widget<Text>(
          find.byKey(const ValueKey('tag-dialog-title')));
      final title = titleText.data ?? '';
      // ignore: avoid_print
      print('edit-tags title at ${c.$2}x $lang: "$title"');
      expect(title, startsWith(tr('Edit tags')),
          reason: 'the dialog title is not the catalogue\'s: "$title"');
      expect(title, contains('Blue Hour'),
          reason: 'the dialog title does not name the track it will write to: '
              '"$title"');

      final window = Offset.zero & c.$1;
      // The Dialog widget is the whole route, so its box is the screen. The
      // surface a person sees is the Material the dialog draws inside it, which
      // is the box that has to be inside the window.
      final dialog = tester.getRect(find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first);
      final fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      final actions = find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate(
            (w) => w is TextButton || w is FilledButton),
      );
      final count = fields.evaluate().length;
      // ignore: avoid_print
      print('edit-tags ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x: dialog ${dialog.top.toStringAsFixed(0)}..'
          '${dialog.bottom.toStringAsFixed(0)} of ${c.$1.height.toInt()}, '
          '$count fields, ${actions.evaluate().length} actions');

      expect(count, greaterThan(0),
          reason: 'the dialog drew no field to measure');
      expect(dialog.top, greaterThanOrEqualTo(window.top - 0.5),
          reason: 'the dialog starts above the top of the window');
      expect(dialog.bottom, lessThanOrEqualTo(window.bottom + 0.5),
          reason: 'the dialog ends ${dialog.bottom - window.bottom} px below the '
              'window');

      for (final e in fields.evaluate()) {
        final r = tester.getRect(find.byWidget(e.widget));
        expect(r.left, greaterThanOrEqualTo(dialog.left - 0.5),
            reason: 'a field starts off the left of the dialog');
        expect(r.right, lessThanOrEqualTo(dialog.right + 0.5),
            reason: 'a field runs ${r.right - dialog.right} px off the right of '
                'the dialog at ${c.$2}x');
      }
      // The actions are pinned below the scrolling body: if they are pushed out
      // of the dialog, the dialog cannot be answered.
      expect(actions.evaluate(), isNotEmpty,
          reason: 'the dialog drew no action button');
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

      // The last field is what a short window strands: drag the body to its end
      // and it has to be inside the dialog.
      for (var i = 0; i < 6; i++) {
        await tester.drag(
            find.descendant(
                of: find.byType(Dialog),
                matching: find.byType(SingleChildScrollView)).first,
            const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      final lastField = tester.getRect(fields.last);
      // ignore: avoid_print
      print('after the drag: last field ${lastField.top.toStringAsFixed(0)}..'
          '${lastField.bottom.toStringAsFixed(0)} in a dialog ending at '
          '${dialog.bottom.toStringAsFixed(0)}');
      expect(lastField.top, greaterThanOrEqualTo(dialog.top - 0.5),
          reason: 'the last field is ${dialog.top - lastField.top} px above the '
              'dialog after dragging to the end');
      expect(lastField.bottom, lessThanOrEqualTo(dialog.bottom + 0.5),
          reason: 'the last field is still ${lastField.bottom - dialog.bottom} '
              'px below the dialog after dragging it to the end');
      expect(tester.takeException(), isNull,
          reason: 'the edit-tags dialog overflowed at ${c.$2}x text');

      if (c.$3 == GxLang.ar) {
        expect(
            Directionality.of(tester.element(fields.first)), TextDirection.rtl,
            reason: 'the dialog is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(of: find.byType(Dialog), matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'no label came out in Arabic');
      }

      // Every line in the dialog: no more height than it has.
      final squeezed = <String>[];
      final heights = <String>[];
      for (final t in find
          .descendant(of: find.byType(Dialog), matching: find.byType(Text))
          .evaluate()) {
        final w = t.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(w));
        final r = tester.getRect(find.byWidget(w));
        if (r.isEmpty) continue;
        heights.add(r.height.toStringAsFixed(0));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          squeezed.add('"${w.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      // ignore: avoid_print
      print('edit-tags lines ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: ${heights.length} lines [${heights.join("/")}], '
          '${squeezed.length} squeezed');
      expect(heights.length, greaterThanOrEqualTo(8),
          reason: 'only ${heights.length} lines were measured');
      expect(squeezed, isEmpty,
          reason: 'these lines are given less height than they need: '
              '${squeezed.join("; ")}');
    });
  }
}
