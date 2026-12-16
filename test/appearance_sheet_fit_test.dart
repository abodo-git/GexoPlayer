import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


/// The appearance sheet's controls at 2x and in Arabic: are they big enough to
/// hit, and does every label fit the box it is given?
///
/// The sheet is two rows of controls: theme chips, then the accent swatches - a
/// 32px circle each, drawn as a tap target and nothing else. At 2x every label
/// in the app doubles and this circle does not, so the one control a thumb has
/// to find by shape is the one that stays the same size.
///
/// Thresholds, named first, in every case: the sheet is inside the window, every
/// control is horizontally inside it, every control's tap target is at least
/// 44x44 - the minimum the transport buttons, the queue row actions and the
/// library favourite button are all held to - no label needs more height than its
/// box, at least two theme chips and six swatches are drawn, and nothing
/// overflows.
///
/// The scale arrives from the platform dispatcher so the whole tree is at 2x, and
/// the Arabic cases guard the two ways they could measure the wrong thing: the
/// sheet has to come out RTL and a label has to come out in Arabic. The direction
/// is read on a control inside the sheet, never on the BottomSheet widget, which
/// sits above the builder that supplies it.
///
/// Measured, and this is the finding: every one of the nine swatches was 32x32 at
/// 1x and at 2x in both languages, while the theme chips were 48 tall at 1x and
/// 58 at 2x. A colour dot is the one control here a thumb finds by shape, and it
/// was the only one that did not grow. They are now 44x44 tap targets with the
/// same 32px circle centred inside, so nothing looks different; the row's spacing
/// went from 10 to 0 because the boxes' own slack is 12, which is the gap the
/// circles had before.
///
/// Two plants, both fired. The fix removed - the first run of this file - fails
/// all four cases with nine targets at 32x32. A theme chip's label in a 10-tall
/// box fails all four with "needs 20.0, has 10.0".
Future<void> openAppearance(
    WidgetTester tester, Size size, double scale, GxLang lang) async {
  GxL10n.lang = lang;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: PlayerPage(
      backend: FakeBackend(),
      persist: false,
      initialTracks: demoTracks(),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tr('Appearance')));
  await tester.pumpAndSettle();
}

/// Added later: the floor in English, which this file did not have - Arabic at the
/// floor was measured and English was not, and English is the language whose words
/// are longer. Nothing found in the controls there: 6 chips and 9 swatches, none
/// under 44, none outside the sheet, nothing squeezed.
///
/// And every line in the sheet, not only the lines inside a chip. Plant: the
/// sheet's "Theme" label put in a 10-tall box, which fails all five cases with
/// "these lines in the sheet are cut by their box" - "Theme" needs 20 and has 10 at
/// 1x, needs 40 at 2x, and "السمة" needs 40 in Arabic.
void main() {
  setUpAll(() => loadTestFonts(arabic: true));
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final c in [
    (const Size(420, 820), 1.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.en),
    (const Size(420, 820), 2.0, GxLang.ar),
    (const Size(360, 480), 2.0, GxLang.ar),
    // The floor in English, which this file did not have: Arabic at the floor was
    // measured and English was not, and the words that wrap are the English ones.
    (const Size(360, 480), 2.0, GxLang.en),
  ]) {
    final lang = c.$3 == GxLang.ar ? 'ar' : 'en';
    testWidgets('the appearance sheet\'s controls hold at '
        '${c.$1.width.toInt()}x${c.$1.height.toInt()} at ${c.$2}x in $lang',
        (tester) async {
      await openAppearance(tester, c.$1, c.$2, c.$3);

      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(BottomSheet)),
      ).scale(10);
      expect(arrived, closeTo(10 * c.$2, 0.01),
          reason: 'the ${c.$2}x scale never reached the sheet: $arrived for a '
              '10px unit');

      final sheet = tester.getRect(find.byType(BottomSheet));
      final chips = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('theme-'));
      final swatches = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('accent-'));

      if (c.$3 == GxLang.ar) {
        expect(
            Directionality.of(
                tester.element(find.byKey(const ValueKey('accent-default')))),
            TextDirection.rtl,
            reason: 'the sheet is LTR in Arabic, so this case measures the '
                'English one');
        final arabic = find
            .descendant(
                of: find.byType(BottomSheet), matching: find.byType(Text))
            .evaluate()
            .where((e) => RegExp(r'[\u0600-\u06FF]')
                .hasMatch((e.widget as Text).data ?? ''));
        expect(arabic, isNotEmpty, reason: 'no label came out in Arabic');
      }

      final small = <String>[];
      final off = <String>[];
      final squeezed = <String>[];
      final sizes = <String>[];
      for (final f in [chips, swatches]) {
        for (final e in f.evaluate()) {
          final key = (e.widget.key! as ValueKey<String>).value;
          final r = tester.getRect(find.byWidget(e.widget));
          sizes.add('$key ${r.width.toStringAsFixed(0)}x'
              '${r.height.toStringAsFixed(0)}');
          if (r.width < 44 - 0.5 || r.height < 44 - 0.5) {
            small.add('$key is ${r.width.toStringAsFixed(0)}x'
                '${r.height.toStringAsFixed(0)}');
          }
          if (r.left < sheet.left - 0.5 || r.right > sheet.right + 0.5) {
            off.add('$key ${r.left.toStringAsFixed(1)}..'
                '${r.right.toStringAsFixed(1)} in a sheet '
                '${sheet.left.toStringAsFixed(1)}..'
                '${sheet.right.toStringAsFixed(1)}');
          }
          for (final t in find
              .descendant(of: find.byWidget(e.widget), matching: find.byType(Text))
              .evaluate()) {
            final w = t.widget as Text;
            final rb = tester.renderObject<RenderBox>(find.byWidget(w));
            final need = rb.getMaxIntrinsicHeight(rb.size.width);
            if (need > rb.size.height + 0.5) {
              squeezed.add('$key: "${w.data}" needs ${need.toStringAsFixed(1)}, '
                  'has ${rb.size.height.toStringAsFixed(1)}');
            }
          }
        }
      }
      // Every line in the sheet, not only the ones inside a chip: a label given
      // less height than it needs is cut with nothing reported, which is the
      // shape that has found two real defects today - the lyrics hint and the
      // Arabic chip names.
      final cut = <String>[];
      for (final e in find
          .descendant(
              of: find.byType(BottomSheet), matching: find.byType(Text))
          .evaluate()) {
        final t = e.widget as Text;
        final rb = tester.renderObject<RenderBox>(find.byWidget(e.widget));
        final need = rb.getMaxIntrinsicHeight(rb.size.width);
        if (need > rb.size.height + 0.5) {
          cut.add('"${t.data}" needs ${need.toStringAsFixed(1)}, has '
              '${rb.size.height.toStringAsFixed(1)}');
        }
      }
      expect(cut, isEmpty,
          reason: 'these lines in the sheet are cut by their box: '
              '${cut.join("; ")}');
      final overflow = tester.takeException();
      // ignore: avoid_print
      print('appearance ${c.$1.width.toInt()}x${c.$1.height.toInt()} at '
          '${c.$2}x $lang: ${chips.evaluate().length} chips, '
          '${swatches.evaluate().length} swatches, sheet '
          '${sheet.top.toStringAsFixed(0)}..${sheet.bottom.toStringAsFixed(0)}, '
          'small ${small.length}, off ${off.length}, overflow '
          '${overflow ?? "none"}');
      // ignore: avoid_print
      print('  sizes: ${sizes.join(", ")}');

      // A sheet that drew nothing passes every loop above by measuring nothing.
      expect(chips.evaluate().length, greaterThanOrEqualTo(2),
          reason: 'only ${chips.evaluate().length} theme chips were drawn');
      expect(swatches.evaluate().length, greaterThanOrEqualTo(6),
          reason: 'only ${swatches.evaluate().length} swatches were drawn');
      expect(sheet.top, greaterThanOrEqualTo(-0.5),
          reason: 'the sheet starts above the window');
      expect(sheet.bottom, lessThanOrEqualTo(c.$1.height + 0.5),
          reason: 'the sheet ends ${sheet.bottom - c.$1.height} px below the '
              'window');
      expect(off, isEmpty,
          reason: 'these controls run outside the sheet: ${off.join("; ")}');
      expect(squeezed, isEmpty,
          reason: 'these labels are given less height than they need: '
              '${squeezed.join("; ")}');
      expect(small, isEmpty,
          reason: 'these tap targets are under 44x44: ${small.join("; ")}');
      expect(overflow, isNull, reason: 'the sheet overflowed at ${c.$2}x');
    });
  }
}
