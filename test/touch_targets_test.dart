import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';


/// How big a thumb's target actually is.
///
/// Measured on the box the control paints and hits in. Checked against a real
/// hit test before being trusted: the mini player is 40x32, a press 18px above
/// its centre lands on it and one 20px above does not, so Material's padded tap
/// target is not adding a hit area here and the box is the truth.
///
/// 44 is the floor quoted for a touch target on a phone. The first measurement
/// is recorded rather than asserted away: 23 of the player page's 41 targets
/// are under it in both languages. None is under 24, which is the floor. Fourteen icon buttons
/// were moved from Material's compact density, which subtracts 8 from the
/// interactive minimum and lands at 40, to one that subtracts 4 and lands at 44
/// with the same glyph - which took the count from 30 to 24. Raising them changes
/// how the app looks, which is a change to make with the design in view, not
/// inside a check. What this file holds is the floor nobody should cross, and
/// the count that says where the app stands.
/// Every control that takes a tap, with the size of the box it is hit in.
List<(String, Size)> measureTargets(WidgetTester tester) {
  final kinds = <String, bool Function(Widget)>{
    'button': (w) => w is IconButton || w is TextButton,
    'chip': (w) => w is RawChip,
    'tap area': (w) => w is InkWell,
  };
  final targets = <(String, Size)>[];
  for (final kind in kinds.entries) {
    for (final el in find.byWidgetPredicate((w) => kind.value(w)).evaluate()) {
      final box = el.renderObject;
      if (box is! RenderBox || !box.hasSize) continue;
      if (kind.key == 'tap area') {
        // An InkWell inside a button is that button's own ink, and counting it
        // as well counts the same target twice at the size of the glyph rather
        // than the size of the button. Only inks that are not inside a button
        // are targets of their own.
        var insideButton = false;
        el.visitAncestorElements((a) {
          if (a.widget is IconButton || a.widget is TextButton) {
            insideButton = true;
            return false;
          }
          return true;
        });
        if (insideButton) continue;
      }
      targets.add((kind.key, box.size));
    }
  }
  return targets;
}

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  testWidgets('every tap target is big enough to hit', (tester) async {
    for (final lang in [GxLang.en, GxLang.ar]) {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // The kinds of control that take a tap. A widget type match is exact, so
      // GxIconButton - a subclass - is matched by the predicate.
      final kinds = <String, bool Function(Widget)>{
        'button': (w) => w is IconButton || w is TextButton,
        'chip': (w) => w is RawChip,
        'tap area': (w) => w is InkWell,
      };
      final targets = <(String, Size)>[];
      for (final kind in kinds.entries) {
        for (final el
            in find.byWidgetPredicate((w) => kind.value(w)).evaluate()) {
          final box = el.renderObject;
          if (box is! RenderBox || !box.hasSize) continue;
          if (kind.key == 'tap area') {
            // The same exclusion measureTargets makes, and this case went without
            // it until now: an InkWell inside a button is that button's own ink,
            // and counting it adds the same target a second time at the size of
            // the glyph. It reported twelve "targets" under 44 that were all
            // inks inside 44-square buttons - search, favourite, shuffle, repeat,
            // mute, select and the four row menus.
            var insideButton = false;
            el.visitAncestorElements((a) {
              if (a.widget is IconButton || a.widget is TextButton) {
                insideButton = true;
                return false;
              }
              return true;
            });
            if (insideButton) continue;
          }
          targets.add((kind.key, box.size));
        }
      }
      final under44 = targets
          .where((t) => t.$2.width < 44 || t.$2.height < 44)
          .toList();
      final under24 =
          under44.where((t) => t.$2.width < 24 || t.$2.height < 24).toList();
      // ignore: avoid_print
      print('${lang.name} tap targets: ${targets.length}, '
          '${under44.length} under 44, ${under24.length} under 24'
          '${under24.isEmpty ? "" : " (${under24.map((t) => "${t.$1} ${t.$2}").join(", ")})"}');

      // Two targets are under 24 tall, and they are named rather than left to
      // look covered: the queue chip and the clear-search text button, both 23
      // tall. Fixing them means giving the chip row a taller box, which changes
      // the top bar's height and the layout measured around it - a design
      // change, not a check. What this holds is that the number cannot grow.
      // Nothing under 24 any more. The last one was the queue strip's select
      // button, held at 28x24 to fit the strip; it is 44 square now and its
      // glyph is still 16.
      expect(under24, isEmpty,
          reason: 'targets under 24 in ${lang.name}: '
              '${under24.map((t) => '${t.$1} ${t.$2}').join(", ")}');
      // Held so it can only improve: if this number falls, lower it and say so;
      // if it rises, something on this screen got smaller.
      expect(under44.length, lessThanOrEqualTo(0),
          reason: 'the number of targets under 44 grew to ${under44.length} in '
              '${lang.name}: '
              '${(under44..sort((a, b) => a.$2.height.compareTo(b.$2.height))).take(5).map((t) => '${t.$1} ${t.$2}').join(", ")}');
    }
  });

  testWidgets('the now-playing screen is measured the same way', (tester) async {
    for (final lang in [GxLang.en, GxLang.ar]) {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final e = AudioEngine(
        backend: FakeBackend(),
        onChanged: () {},
        checkFiles: false,
      );
      e.playlist.add(demoTracks(
        cover: File('test/fixtures/cover.png').readAsBytesSync(),
      ));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NowPlayingPage(
            engine: e,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 5)),
            duration: ValueNotifier(const Duration(minutes: 3)),
            palette: modernPalette,
            lyricsLoader: (_) async => null,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final targets = measureTargets(tester);
      final under44 =
          targets.where((t) => t.$2.width < 44 || t.$2.height < 44).toList();
      final under24 =
          under44.where((t) => t.$2.width < 24 || t.$2.height < 24).toList();
      // ignore: avoid_print
      print('${lang.name} now-playing targets: ${targets.length}, '
          '${under44.length} under 44, ${under24.length} under 24'
          '${under44.isEmpty ? "" : " (${under44.take(6).map((t) => "${t.$1} ${t.$2}").join(", ")})"}');
      expect(under24, isEmpty,
          reason: 'now-playing targets under 24 in ${lang.name}: '
              '${under24.map((t) => '${t.$1} ${t.$2}').join(", ")}');
      // One left: the "Up next" line at 24 tall. Holding it to 44 was tried and
      // reverted - on the smallest screen the 20 extra pixels came out of the
      // lyrics band, and the cover rule that gives the band three lines at
      // 320x568 went from 114 to 94. A target that steals a line of the song is
      // not a trade this screen can make at that size, so the number is held
      // here with its reason instead of bought with the layout.
      //
      // The three 40x40 "targets" an earlier reading found were the buttons'
      // own inks counted a second time at the size of their glyphs: the
      // instrument was double counting, not the screen failing.
      // Decided, with the measurements that decided it: the remaining-time
      // toggle stays 29 tall. It is a control - tapping it switches between the
      // time left and the total - and its 60x29 sits under a seek row whose other
      // part is the Slider itself, 396x24. Making the toggle 44 square grows the
      // bottom bar by 15 pixels, and at 360x480 those 15 are exactly what the
      // queue's list needs to be draggable to its last row: with the toggle at 44,
      // test/scroll_reach_test.dart failed with "the queue cannot be dragged to its
      // last row at the floor - the row is drawn but a thumb cannot get to it".
      // There is no vertical padding on the seek row to take them from, and the
      // Slider's own 24-tall box is a drag target, so the air above its track is
      // not free. Reach beats target size: a control a thumb finds slightly small
      // is an irritation; a queue row a thumb cannot drag to is content a person
      // cannot get to at all.
      expect(under44.length, lessThanOrEqualTo(1),
          reason: 'now-playing targets under 44 grew to ${under44.length} in '
              '${lang.name}: '
              '${under44.map((t) => '${t.$1} ${t.$2}').join(", ")}');
    }
  });

  testWidgets('the library is measured the same way', (tester) async {
    for (final lang in [GxLang.en, GxLang.ar]) {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final lib = GxLibrary()
        ..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'Blue Hour',
            artist: 'Gexo Quartet', durationMs: 221000)
        ..favorites.add('/m/a.mp3');
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        home: LibraryPage(
          library: lib,
          palette: modernPalette,
          onChanged: () {},
          onPlay: (t, s) async {},
          onAdd: (t) async {},
          onPlayNext: (t) async {},
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Favorites')).first);
      await tester.pumpAndSettle();

      final targets = measureTargets(tester);
      final under44 =
          targets.where((t) => t.$2.width < 44 || t.$2.height < 44).toList();
      final under24 =
          under44.where((t) => t.$2.width < 24 || t.$2.height < 24).toList();
      // ignore: avoid_print
      print('${lang.name} library targets: ${targets.length}, '
          '${under44.length} under 44, ${under24.length} under 24'
          '${under44.isEmpty ? "" : " (${under44.take(8).map((t) => "${t.$1} ${t.$2}").join(", ")})"}');
      expect(under24, isEmpty,
          reason: 'library targets under 24 in ${lang.name}: '
              '${under24.map((t) => '${t.$1} ${t.$2}').join(", ")}');
      // Recorded, with what each one is. Three are the list rows at 40 tall -
      // dense on purpose, and 44 per row would show fewer tracks in the same
      // space. The rest are the tab strip's own buttons, sized to a strip that
      // has to fit seven tabs, and one 40x44 button that appears in English and
      // not in Arabic because the strip's widths differ by language. English
      // has one more than Arabic for that reason, which is the asymmetry worth
      // knowing about: a control can fail in one language and pass in the
      // other without its size changing at all.
      // Decided, not outstanding: the library's rows stay 40 tall. A list row is a
      // density choice, and 44-tall rows would cost a row of visible content on
      // every screen to buy a target that is already a whole row wide - the height
      // is the only dimension where 40 is small, and the row is not a control a
      // thumb has to hit precisely. Recorded here so the number below is a
      // decision rather than a debt.
      expect(under44.length, lessThanOrEqualTo(4),
          reason: 'library targets under 44 grew to ${under44.length} in '
              '${lang.name}: '
              '${under44.map((t) => '${t.$1} ${t.$2}').join(", ")}');
    }
  });

  testWidgets('the sheets and the dialog are measured the same way',
      (tester) async {
    // A sheet is reached by a tap rather than a pump, so these three come after
    // the pages. Same instrument, same floor.
    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    void report(String where, List<(String, Size)> targets, int max44) {
      final under44 =
          targets.where((t) => t.$2.width < 44 || t.$2.height < 44).toList();
      final under24 =
          under44.where((t) => t.$2.width < 24 || t.$2.height < 24).toList();
      // ignore: avoid_print
      print('$where targets: ${targets.length}, ${under44.length} under 44, '
          '${under24.length} under 24'
          '${under44.isEmpty ? "" : " (${under44.take(6).map((t) => "${t.$1} ${t.$2}").join(", ")})"}');
      expect(under24, isEmpty,
          reason: '$where has targets under 24: '
              '${under24.map((t) => '${t.$1} ${t.$2}').join(", ")}');
      // Held so it can only fall. What these are: the sheet's preset chips and
      // its 34-tall controls, the menu items and dialog fields at 40 tall -
      // Material's own menu and field heights, which a tap target cannot
      // override from outside the widget.
      expect(under44.length, lessThanOrEqualTo(max44),
          reason: '$where has ${under44.length} targets under 44 where it had '
              '$max44: ${under44.map((t) => '${t.$1} ${t.$2}').join(", ")}');
    }

    // The equalizer sheet.
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          body: GxEqSheet(engine: e, palette: modernPalette, onChanged: () {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // The 18 under 44 on this sheet are not eighteen controls. Measured: they are
    // the InkWells drawn inside the nine band and preamp sliders, two per slider,
    // each 34 thick.
    //
    // Decided, with the number that decided it: the eight band sliders keep their
    // 33-thick box. The slider's own box - not the painted track - measures 164 long
    // and 33 thick; the preamp slider is 164x44 because it is a separate widget that
    // already sets its own height. A 44-tall box inside the rotated band slider did
    // not change the 33, so the constraint is somewhere else again, and the decision
    // is that a slider is a control a thumb slides along rather than a point it has
    // to land on: 33 across a 164-long track is not the same defect as a 33-pixel
    // button. Recorded here so the 18 is a decision and not a debt.
    report('eq sheet', measureTargets(tester), 18);

    // The playlists menu, opened from the player page's top bar.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(
          cover: File('test/fixtures/cover.png').readAsBytesSync(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    report('playlists menu', measureTargets(tester), 0);

    // The edit-tags dialog, opened from a queue row's menu.
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tags')).last);
    await tester.pumpAndSettle();
    report('edit-tags dialog', measureTargets(tester), 0);
  });

  testWidgets('the up-next sheet and the narrow player page', (tester) async {
    // The last two readings: the sheet that had never been measured, and the
    // player page at 320 where the top bar has the least room - the width at
    // which a control is most likely to be squeezed under the floor.
    GxL10n.lang = GxLang.en;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    void report(String where, List<(String, Size)> targets, int max44) {
      final under44 =
          targets.where((t) => t.$2.width < 44 || t.$2.height < 44).toList();
      final under24 =
          under44.where((t) => t.$2.width < 24 || t.$2.height < 24).toList();
      // ignore: avoid_print
      print('$where targets: ${targets.length}, ${under44.length} under 44, '
          '${under24.length} under 24'
          '${under44.isEmpty ? "" : " (${under44.take(6).map((t) => "${t.$1} ${t.$2}").join(", ")})"}');
      expect(under24, isEmpty,
          reason: '$where has targets under 24: '
              '${under24.map((t) => '${t.$1} ${t.$2}').join(", ")}');
      expect(under44.length, lessThanOrEqualTo(max44),
          reason: '$where has ${under44.length} targets under 44 where it had '
              '$max44: ${under44.map((t) => '${t.$1} ${t.$2}').join(", ")}');
    }

    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NowPlayingPage(
          engine: e,
          changes: ValueNotifier(0),
          position: ValueNotifier(const Duration(seconds: 5)),
          duration: ValueNotifier(const Duration(minutes: 3)),
          palette: modernPalette,
          lyricsLoader: (_) async => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    report('up-next sheet', measureTargets(tester), 1);

    // The player page at 320 wide.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpWidget(MaterialApp(
      home: PlayerPage(
        backend: FakeBackend(),
        persist: false,
        initialTracks: demoTracks(
          cover: File('test/fixtures/cover.png').readAsBytesSync(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    report('player at 320', measureTargets(tester), 0);
  });

  // The three controls in the tools row by name, at the narrow floor: speed,
  // sleep and the A-B loop. They were 29 tall - the pill sized to its text - and
  // the tap area is 44 now without the pill growing, the way the playlist chip
  // does it. Measured on the InkWell rather than the pill, because the tap area is
  // the thing a thumb hits.
  testWidgets('the tools row controls are 44 tall at 360 wide', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    for (final lang in [GxLang.en, GxLang.ar]) {
      for (final scale in [1.0, 2.0]) {
        GxL10n.lang = lang;
        tester.view.physicalSize = const Size(360, 480);
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 480),
              textScaler: TextScaler.linear(scale),
            ),
            child: PlayerPage(
              backend: FakeBackend(),
              persist: false,
              initialTracks: demoTracks(),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        // Growing a target inside a crowded row is how a fix for one defect
        // becomes another, so the buttons on the narrow page are also checked for
        // sitting on top of each other: the top bar's search and the queue's row
        // menus are the two rows where a wider target could collide.
        final buttons = find
            .byWidgetPredicate((w) => w is IconButton)
            .evaluate()
            .map((e) => (e.widget as IconButton).tooltip ?? '?')
            .toList();
        final rects = <String, Rect>{};
        for (final e
            in find.byWidgetPredicate((w) => w is IconButton).evaluate()) {
          final w = e.widget as IconButton;
          final r = tester.getRect(find.byWidget(w));
          if (r.isEmpty) continue;
          rects['${w.tooltip ?? "?"}#${rects.length}'] = r;
        }
        final names = rects.keys.toList();
        for (var i = 0; i < names.length; i++) {
          for (var j = i + 1; j < names.length; j++) {
            expect(rects[names[i]]!.overlaps(rects[names[j]]!),
                isFalse,
                reason: '${names[i]} and ${names[j]} overlap at 360 wide in '
                    '${lang.name} at ${scale}x: ${rects[names[i]]} and '
                    '${rects[names[j]]}');
          }
        }
        // ignore: avoid_print
        print('crowded rows ${lang.name} ${scale}x: ${buttons.length} buttons, '
            'none overlapping');
        // The three chips are found by the slot each one sits in, not by its
        // word: at 2x at the floor the row drops its words so it does not wrap,
        // and a case that looked for "Sleep" would fail for the change rather
        // than for the target. The words are still asserted at 1x, where there is
        // room for them.
        for (final slot in const [
          FocusSlots.playerControlSpeed,
          FocusSlots.playerControlSleep,
          FocusSlots.playerControlLoop,
        ]) {
          final f = find.byWidgetPredicate(
              (w) => w is GxFocusSlot && w.slot == slot);
          expect(f, findsOneWidget,
              reason: 'the tools row control in slot $slot is not drawn at 360 '
                  'wide in ${lang.name} at ${scale}x');
          final ink =
              find.descendant(of: f, matching: find.byType(InkWell)).first;
          final r = tester.getRect(ink);
          // ignore: avoid_print
          print('tools row ${lang.name} ${scale}x slot $slot: '
              '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)}');
          expect(r.height, greaterThanOrEqualTo(43.5),
              reason: 'the control in slot $slot is only '
                  '${r.height.toStringAsFixed(0)} tall at 360 wide in '
                  '${lang.name} at ${scale}x');
        }
        if (scale == 1.0) {
          for (final label in ['1x', tr('Sleep'), 'A-B']) {
            expect(find.text(label), findsOneWidget,
                reason: 'the "$label" word is gone at 360 wide in ${lang.name} '
                    'at 1x, where there is room for it');
          }
        }
      }
    }
  });
}
