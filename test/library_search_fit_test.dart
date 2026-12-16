import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// The library's search field at 2x, inside the app bar.
///
/// The field replaces the app bar's title while searching, and an AppBar's
/// toolbar is a fixed 56 unless a page says otherwise. The field's own text grows
/// with the text setting and the toolbar does not, so at 2x the field can be
/// given less height than its line needs - cut inside the bar, with no overflow
/// reported anywhere because nothing overflows: the box is simply too short.
///
/// Thresholds, named first, in every case:
///   - the search button opens the field, and typing fills it;
///   - the field's own editable box needs no more height than the field gives it;
///   - the field is inside the app bar and inside the window;
///   - nothing overflows.
///
/// The scale comes from the platform dispatcher rather than a MediaQuery widget
/// with fixed data, so the whole tree is at 2x.
///
/// Measured at 420x600 at 1x, at 2x and at 2x in Arabic, and 900x620 at 2x: the
/// field is 340 wide on a phone and 820 at the floor, 31 tall at 1x and 38 at 2x
/// inside a 56-tall app bar, and its own editable box needs 23 and 30 - exactly
/// what it is given. So the toolbar has room for the field at 2x and this is a
/// guard.
///
/// Measured after the Arabic cases were added: at 360x480 at 2x in Arabic the
/// field is 280x38 in the same 56-tall bar with its text needing 30 and having
/// 30, and the button beside it is 48 square at every size. Nothing found there
/// either.
///
/// One plant that did not fire, and what it says: constraints tightFor(32x32) on
/// the button left it 48 square, because Material expands an IconButton back to
/// its own minimum. So a 44 assertion on that button could never fail and was
/// replaced with containment in the bar and no overlap with the field - the two
/// things that can actually go wrong beside a field that grows with the text.
///
/// One plant that did: the field's own text 15 -> 40. All four cases fail on "the field is
/// outside the app bar": it grows to 88 inside a bar that stays 56. The
/// needs-versus-has check does not fire, because the field follows its text - it
/// is a guard against a fixed-height wrapper, and the app-bar containment is what
/// catches a font that outgrows the bar.
Future<void> openLibrary(WidgetTester tester, Size size, double scale,
    GxLang lang, {double keyboard = 0}) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final lib = GxLibrary();
  for (var a = 0; a < 4; a++) {
    for (var t = 0; t < 3; t++) {
      final path = '/m/album${a.toString().padLeft(2, '0')}-$t.mp3';
      lib.entries[path] = GxEntry(
        path,
        'Track ${t + 1}',
        artist: 'Artist ${a.toString().padLeft(2, '0')}',
        album: 'Album ${a.toString().padLeft(2, '0')}',
      )..durationMs = 200000;
    }
  }
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(
        size: size, viewInsets: EdgeInsets.only(bottom: keyboard)),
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
  )));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in <(Size, double, GxLang)>[
    (const Size(420, 600), 1.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.en),
    (const Size(420, 600), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.en),
    // The narrow floor and the wide window in Arabic, added last: the field
    // shares the app bar with the button that opened it, and in Arabic that
    // button sits on the other side.
    (const Size(360, 480), 2.0, GxLang.ar),
    (const Size(900, 620), 2.0, GxLang.ar),
  ]) {
    testWidgets('the library search field holds its text at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x ${c.$3.name}',
        (tester) async {
      await openLibrary(tester, c.$1, c.$2, c.$3);

      await tester.tap(find.byKey(const ValueKey('lib-search')));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(field, findsOneWidget, reason: 'the search field did not open');
      final fieldRect = tester.getRect(field);

      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      expect(editable, findsOneWidget,
          reason: 'the field has no editable box to measure');
      final erb = tester.renderObject<RenderBox>(editable.first);
      final need = erb.getMaxIntrinsicHeight(erb.size.width);
      final has = erb.size.height;

      final appBar = tester.getRect(find.byType(AppBar));
      await tester.enterText(field, 'a query long enough to need the room');
      await tester.pumpAndSettle();
      final after = tester.getRect(field);
      // The button that opened the field stays in the bar beside it, and at 2x it
      // has the least room of anything there: 44 square is the floor the rest of
      // the app holds its controls to.
      final closeBtn = tester.getRect(find.byKey(const ValueKey('lib-search')));
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('library search ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x ${c.$3.name}: field '
          '${fieldRect.width.toStringAsFixed(0)}x'
          '${fieldRect.height.toStringAsFixed(1)}, text needs '
          '${need.toStringAsFixed(1)} has ${has.toStringAsFixed(1)}, '
          'appbar ${appBar.height.toStringAsFixed(0)}, after typing '
          '${after.height.toStringAsFixed(1)}, close button '
          '${closeBtn.width.toStringAsFixed(0)}x'
          '${closeBtn.height.toStringAsFixed(0)}, '
          'overflow ${overflow ?? "none"}');

      expect(need, lessThanOrEqualTo(has + 0.5),
          reason: 'the field gives its own text ${has.toStringAsFixed(1)} but '
              'the line needs ${need.toStringAsFixed(1)}: it is cut inside the '
              'app bar');
      expect(fieldRect.top, greaterThanOrEqualTo(appBar.top - 0.5));
      expect(fieldRect.bottom, lessThanOrEqualTo(appBar.bottom + 0.5),
          reason: 'the field is outside the app bar: $fieldRect in $appBar');
      expect(after.height, closeTo(fieldRect.height, 0.5),
          reason: 'typing changed the field height');
      // The button stays whole and does not end up under the field. Not a 44
      // check: that plant was tried - constraints tightFor(32x32) on the button -
      // and it did not fire, because Material expands an IconButton back out to
      // its own minimum whatever constraints it is handed, so the button is 48
      // square by construction and an assertion on it would be decoration. What
      // can go wrong beside a growing field is the two sharing the same pixels.
      expect(closeBtn.overlaps(fieldRect), isFalse,
          reason: 'the field and the button that closes it overlap: '
              '$fieldRect and $closeBtn');
      expect(closeBtn.top, greaterThanOrEqualTo(appBar.top - 0.5));
      expect(closeBtn.bottom, lessThanOrEqualTo(appBar.bottom + 0.5),
          reason: 'the search button is outside the app bar: '
              '$closeBtn in $appBar');
      expect(overflow, isNull, reason: 'the library page overflowed at 2x');
    });
  }

  // The search field with the keyboard up, at the floor. The field is the reason
  // the keyboard is on screen and it sits in the app bar, so it is never the part
  // at risk - the results are. Above them the list draws two full rows of labelled
  // buttons at 2x (Play all with Add to queue, then Play next), which came to 100
  // of the 200 the floor leaves above a 280 tall keyboard: measured, the results
  // list had 11 px of window and nothing readable in it, and 91 px at a 200 tall
  // keyboard. With the keyboard up those three actions are one row of icons, each
  // keeping its name as its semantics label, and the list got 61 and 141.
  //
  // The numbers are asserted per case because they are what the change bought:
  // minList is the floor each case must keep.
  //
  // Plant: compactActions forced false brings the labelled block back and every
  // case fails on its minList - 91 against 130 at a 200 tall keyboard, 11 against
  // 60 at a 280 tall one.
  for (final c in <(Size, double, GxLang, double, double)>[
    (const Size(360, 480), 2.0, GxLang.en, 200.0, 130.0),
    (const Size(360, 480), 2.0, GxLang.ar, 200.0, 130.0),
    (const Size(360, 480), 2.0, GxLang.en, 280.0, 60.0),
    (const Size(360, 480), 1.0, GxLang.en, 200.0, 130.0),
  ]) {
    testWidgets('the library results keep their room above a '
        '${c.$4.toInt()} tall keyboard at the floor in ${c.$3.name}',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await openLibrary(tester, c.$1, c.$2, c.$3, keyboard: c.$4);
      await tester.tap(find.byKey(const ValueKey('lib-search')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'a');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull,
          reason: 'the library page overflowed with the keyboard up at ${c.$2}x');

      final top = c.$1.height - c.$4;
      final field = tester.getRect(find.byType(TextField).first);
      final closeBtn = tester.getRect(find.byKey(const ValueKey('lib-search')));
      final list = tester.getRect(find.byType(ListView).first);
      final rows = find.byType(ListTile);
      // ignore: avoid_print
      print('library search with a ${c.$4.toInt()} tall keyboard at ${c.$2}x '
          '${c.$3.name}: keyboard from ${top.toStringAsFixed(0)}, field '
          '${field.top.toStringAsFixed(0)}..${field.bottom.toStringAsFixed(0)}, '
          'close ${closeBtn.top.toStringAsFixed(0)}..'
          '${closeBtn.bottom.toStringAsFixed(0)}, list '
          '${list.top.toStringAsFixed(0)}..${list.bottom.toStringAsFixed(0)} '
          '(${list.height.toStringAsFixed(0)} tall), ${rows.evaluate().length} '
          'rows');

      // The two things that must never go behind the keyboard: the field being
      // typed into, and the button that leaves the search.
      expect(field.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the field is ${field.bottom - top} px behind the keyboard');
      expect(closeBtn.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the close-search button is ${closeBtn.bottom - top} px '
              'behind the keyboard');
      expect(list.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the results list ends ${list.bottom - top} px behind the '
              'keyboard');
      expect(list.height, greaterThanOrEqualTo(c.$5),
          reason: 'the results list is only ${list.height} tall with the '
              'keyboard up, under the ${c.$5} this case keeps');
      expect(rows.evaluate(), isNotEmpty,
          reason: 'no result row was built at all');

      // Every action the labelled block offers is still there, and each keeps its
      // name: one row of icons is a smaller shape, not a smaller set.
      for (final label in [tr('Play all'), tr('Add to queue'), tr('Play next')]) {
        expect(find.bySemanticsLabel(label), findsWidgets,
            reason: '"$label" has no reachable control with the keyboard up, so '
                'the room the results gained was bought with an action');
      }
      // Disposed here, not in a tearDown: the framework checks for a live handle
      // before tearDowns run, and every case failed on that rather than on
      // anything it was measuring.
      semantics.dispose();
      final playAll = tester.getRect(find.byKey(const ValueKey('lib-play-all')));
      expect(playAll.width, greaterThanOrEqualTo(44.0),
          reason: 'the compact action is ${playAll.width} wide, under the 44 '
              'floor');
      expect(playAll.height, greaterThanOrEqualTo(44.0),
          reason: 'the compact action is ${playAll.height} tall, under the 44 '
              'floor');
      expect(playAll.bottom, lessThanOrEqualTo(top + 0.5),
          reason: 'the action row is ${playAll.bottom - top} px behind the '
              'keyboard');
    });
  }
}
