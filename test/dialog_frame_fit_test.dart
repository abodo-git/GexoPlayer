import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// GxDialogFrame's promise, tested on the frame itself.
///
/// The frame's contract is that its actions are inside its surface whatever it
/// is handed. That broke in the all-missing dialog, where the playlist's name is
/// the title: a long name at 2x grew the title until the action row was drawn 3px
/// below the surface. The dialog's own case covers that with real data; this file
/// covers the frame with a title no dialog would ever have, because the frame is
/// the thing that has to hold.
///
/// Threshold, named first: at each case the dialog's surface is inside the
/// window, every action is fully inside that surface, the title's first line is
/// inside it, a drag to the end brings the body inside it, nothing overflows, and
/// the dialog drew its actions at all.
final _absurd = List.filled(1000, 'ط').join();

Future<void> openFrame(WidgetTester tester, Size size, double scale) async {
  GxL10n.lang = GxLang.en;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  final nav = GlobalKey<NavigatorState>();
  // The scaler above the app: the dialog is built by the navigator, above the
  // home widget, so a scaler inside home never reaches it.
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      home: const Scaffold(body: SizedBox.expand()),
    ),
  ));
  await tester.pumpAndSettle();
  showGxDialog<void>(
    context: nav.currentContext!,
    palette: modernPalette,
    builder: (ctx) => GxDialogFrame(
      palette: modernPalette,
      title: Text(_absurd),
      body: Text('${tr('None of these tracks can be found')} (3)'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('Save'))),
      ],
    ),
  );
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
    testWidgets('the dialog frame holds a thousand-character title at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} ${c.$2}x', (tester) async {
      await openFrame(tester, c.$1, c.$2);

      final surface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      final arrived = MediaQuery.textScalerOf(tester.element(surface)).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the dialog: $arrived for a '
              '10px unit');

      final window = Offset.zero & c.$1;
      final dialog = tester.getRect(surface);
      final actions = find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate(
            (w) => w is TextButton || w is FilledButton),
      );
      final title = tester.getRect(find.text(_absurd));
      final body = tester.getRect(find.textContaining(tr('None of these tracks')));
      // ignore: avoid_print
      print('frame ${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x: '
          'dialog ${dialog.top.toStringAsFixed(0)}..'
          '${dialog.bottom.toStringAsFixed(0)}, title top '
          '${title.top.toStringAsFixed(0)}, '
          '${actions.evaluate().length} actions');

      expect(actions.evaluate().length, greaterThanOrEqualTo(2),
          reason: 'the frame drew fewer than two actions');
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
                'dialog surface at ${c.$2}x - a title pushed it out');
        expect(r.left, greaterThanOrEqualTo(dialog.left - 0.5),
            reason: 'an action starts off the left of the dialog');
        expect(r.right, lessThanOrEqualTo(dialog.right + 0.5),
            reason: 'an action runs ${r.right - dialog.right} px off the right '
                'of the dialog at ${c.$2}x');
      }
      // The first line of the title is what a person reads first, so it has to
      // be inside the surface; the rest of a thousand characters can scroll.
      expect(title.top, greaterThanOrEqualTo(dialog.top - 0.5),
          reason: 'the title starts ${dialog.top - title.top} px above the '
              'dialog surface');

      // The body has to be reachable past an absurd title.
      for (var i = 0; i < 20; i++) {
        await tester.drag(
            find.descendant(
                of: find.byType(Dialog),
                matching: find.byType(SingleChildScrollView)).first,
            const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      final end = tester.getRect(find.textContaining(tr('None of these tracks')));
      // ignore: avoid_print
      print('after the drag: body ${end.top.toStringAsFixed(0)}..'
          '${end.bottom.toStringAsFixed(0)} in a dialog ending at '
          '${dialog.bottom.toStringAsFixed(0)}');
      expect(end.top, greaterThanOrEqualTo(dialog.top - 0.5),
          reason: 'the body is above the dialog after the drag');
      expect(end.bottom, lessThanOrEqualTo(dialog.bottom + 0.5),
          reason: 'the body is still ${end.bottom - dialog.bottom} px below the '
              'dialog after dragging it to the end, so it cannot be read');
      expect(tester.takeException(), isNull,
          reason: 'the dialog overflowed at ${c.$2}x text');
      expect(body, isNotNull);
    });
  }
}
