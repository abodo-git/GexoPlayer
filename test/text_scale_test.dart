import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/frame.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// What a large text setting does to the player page.
///
/// The scale is the platform text scaler the widget tree reads, not a zoom or a
/// font size set on one widget: a check that sets a scale the app never receives
/// measures a layout the app cannot produce. The first assertion in each case is
/// that the scale arrived, before anything under it is measured.
///
/// Measured: the queue rows grow with the text - 44, 44 and 55 at 1.0, 1.3 and
/// 2.0 - and each row's title still fits inside its row, so nothing is clipped.
/// The first two used to be 40 and 41: the row now carries a 44 floor, because
/// 40 is under the smallest a thumb target may be, measured at the window's
/// floor in test/scroll_reach_test.dart.
///
/// The limitation this records: the reveal that brings the playing row into view
/// is computed against a declared 40 pitch, and at 2.0 a row is 55. The scroll
/// still lands near the row but not centred on it, and the fix is to measure the
/// pitch from the rendered row rather than declare it. That is a change to the
/// scroll math, not a check, so it is named here instead of being quietly wrong.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the queue rows carry a ${scale}x text setting', (tester) async {
      GxL10n.lang = GxLang.en;
      const size = Size(420, 820);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(
              cover: File('test/fixtures/cover.png').readAsBytesSync(),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // The scale arrived, before anything measured under it is trusted.
      final arrived = MediaQuery.textScalerOf(
        tester.element(find.byType(PlayerPage)),
      ).scale(10);
      expect(arrived, closeTo(10 * scale, 0.01),
          reason: 'the app never received the ${scale}x scale: it reads '
              '$arrived for a 10px unit');

      final row = tester.getRect(find.byType(ListTile).first);
      final title = tester.getRect(find.text('Blue Hour').first);
      // ignore: avoid_print
      print('${scale}x: row ${row.height}, title ${title.height}');

      // The title fits inside its row: nothing is clipped, and the row grew to
      // make room rather than the text shrinking to fit.
      expect(title.height, lessThanOrEqualTo(row.height),
          reason: 'at ${scale}x the title is ${title.height} tall inside a '
              '${row.height} row');
      // The row grows to fit rather than clipping: 40 at 1.0, 41 at 1.3, 55 at
      // 2.0. It does not grow in proportion to the scale, and it does not need
      // to - what matters is that the text inside it fits, which is asserted
      // above. What this holds is that a larger setting makes the row taller at
      // all rather than squeezing the text into a fixed box.
      if (scale > 1.0) {
        expect(row.height, greaterThan(40.0),
            reason: 'at ${scale}x the row is still ${row.height} tall, so the '
                'text was squeezed into a fixed box');
      }
      // No overflow was thrown while building it.
      expect(tester.takeException(), isNull);
    });
  }

  // The empty player is the first screen a person sees, and it is the screen a
  // layout change is least likely to be tried on, because every test that has
  // a queue looks like a better test. Measured at 2x in both languages on a
  // 360x640 window: the sentence, the add-files button and the tools row all
  // fit, the button is on screen and hit-testable, and nothing overflowed.
  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('the empty player holds at 2x, ${lang.name}', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      GxL10n.lang = lang;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(backend: FakeBackend(), persist: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        MediaQuery.textScalerOf(tester.element(find.byType(PlayerPage)))
            .scale(10),
        closeTo(20, 0.01),
        reason: 'the 2x setting arrived',
      );
      final add = find.text(tr('Add files'));
      expect(add, findsOneWidget, reason: 'the way to add music is on screen');
      expect(add.hitTestable(), findsOneWidget);
      final rect = tester.getRect(add);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(640));
      expect(tester.takeException(), isNull, reason: 'nothing overflowed');
    });
  }

  testWidgets('the reveal measures the row it is centring, at 2x', (tester) async {
    // Proved at 2x only, and that is the point: at 1.0 the declared 40 and the
    // rendered 40 are the same number, so a test written there passes whether
    // the fix exists or not. Here the two numbers differ, and the case prints
    // both when it fails.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(
            cover: File('test/fixtures/cover.png').readAsBytesSync(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final arrived = MediaQuery.textScalerOf(
      tester.element(find.byType(PlayerPage)),
    ).scale(10);
    expect(arrived, closeTo(20, 0.01), reason: 'the 2x scale did not arrive');

    final row = tester.getRect(find.byType(ListTile).first);
    final state = tester.state<State<StatefulWidget>>(
      find.byType(PlayerPage),
    ) as dynamic;
    final pitch = state.queuePitchForTest as double;
    // ignore: avoid_print
    print('2x: row drawn ${row.height}, reveal pitch $pitch');
    expect(pitch, closeTo(row.height, 0.01),
        reason: 'the reveal is centring rows on a pitch of $pitch while the row '
            'is drawn ${row.height} tall: at this text size those two numbers '
            'differ, and the reveal lands off centre by the difference');
  });

  testWidgets('the up-next sheet holds at 2x', (tester) async {
    // The sheet that says what plays next, at the largest setting: its rows are
    // a title, an artist and a duration on one line, which is the arrangement a
    // large setting squeezes first.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final e = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    e.playlist.add(demoTracks());
    // The scaler sits above the app, not inside its home. A modal is built by
    // the navigator, which is above the home widget, so a MediaQuery under the
    // app never reaches the sheet - and this case measured a 1x sheet while
    // asserting 2x until the scaler moved here and the arrival was checked on
    // the sheet itself.
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(2.0),
      ),
      child: MaterialApp(
        home: Scaffold(
          body: NowPlayingPage(
            engine: e,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 30)),
            duration: ValueNotifier(const Duration(minutes: 3)),
            palette: modernPalette,
            lyricsLoader: (_) async => null,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-up-next')));
    await tester.pumpAndSettle();
    expect(
      MediaQuery.textScalerOf(tester.element(find.byType(BottomSheet)))
          .scale(10),
      closeTo(20, 0.01),
      reason: 'the 2x scale did not arrive on the up-next sheet',
    );

    final rows = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(ListTile),
    );
    expect(rows, findsWidgets, reason: 'the up-next sheet drew no rows');
    final screen = tester.getRect(find.byType(MaterialApp));
    for (final element in rows.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      // ignore: avoid_print
      print('2x up-next row: ${rect.width} x ${rect.height} at ${rect.left}');
      expect(rect.left, greaterThanOrEqualTo(screen.left - 0.5),
          reason: 'an up-next row starts off the left edge at 2x');
      expect(rect.right, lessThanOrEqualTo(screen.right + 0.5),
          reason: 'an up-next row runs off the right edge at 2x');
    }
    expect(tester.takeException(), isNull,
        reason: 'the up-next sheet overflowed at 2x');
  });

  testWidgets('the playlist menu holds at 2x', (tester) async {
    // The last of the app's raised surfaces at the largest setting: a menu with
    // the library entry, the saved playlists by name, save, import and export.
    // Its labels are long in Arabic, which is where a 2x setting meets a name
    // that already needed the room.
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary();
    for (final t in demoTracks()) {
      lib.entries[t.path] = GxEntry(t.path, t.title)..durationMs = 200000;
    }
    lib.createPlaylist('قائمة', paths: const ['/demo/blue_hour.mp3'], id: 'p0');
    // The scaler sits above the app: a menu is built in an overlay above the
    // home widget, so a MediaQuery under the app never reaches it and this case
    // was measuring a 1x menu while asserting 2x.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            initialLibrary: lib,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-menu-button')));
    await tester.pumpAndSettle();
    expect(
      MediaQuery.textScalerOf(tester.element(find.byType(MenuItemButton).first))
          .scale(10),
      closeTo(20, 0.01),
      reason: 'the 2x scale did not arrive on the playlist menu',
    );

    // MenuAnchor builds MenuItemButtons, not PopupMenuItems: measuring the
    // wrong type found zero and the case passed on an empty loop, which is the
    // shape of a green that proves nothing. The count is asserted below.
    final items = find.byType(MenuItemButton);
    final screen = tester.getRect(find.byType(MaterialApp));
    var measured = 0;
    for (final element in items.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      // The label has to fit inside the item it is drawn in: an item that is
      // shorter than its own text clips it, and clipping is what a person at a
      // large setting actually sees.
      final label = find.descendant(
        of: find.byWidget(element.widget),
        matching: find.byType(Text),
      );
      if (label.evaluate().isNotEmpty) {
        final text = tester.getRect(label.first);
        // ignore: avoid_print
        print('2x playlist menu item: ${rect.width} x ${rect.height}, '
            'label ${text.height}');
        expect(text.height, lessThanOrEqualTo(rect.height),
            reason: 'a menu label ${text.height} tall is drawn in a '
                '${rect.height} item at 2x');
      } else {
        // ignore: avoid_print
        print('2x playlist menu item: ${rect.width} x ${rect.height}, no label');
      }
      expect(rect.left, greaterThanOrEqualTo(screen.left - 0.5),
          reason: 'a menu item starts off the left edge at 2x');
      expect(rect.right, lessThanOrEqualTo(screen.right + 0.5),
          reason: 'a menu item runs off the right edge at 2x');
      measured++;
    }
    // ignore: avoid_print
    print('2x playlist menu items measured: $measured');
    expect(measured, greaterThanOrEqualTo(5),
        reason: 'the menu drew $measured items - the library entry, the saved '
            'playlist, save, import and export are five at least, so zero or a '
            'few means the loop measured nothing');
    expect(tester.takeException(), isNull,
        reason: 'the playlist menu overflowed at 2x');
  });

  testWidgets('the edit-tags dialog holds at 2x', (tester) async {
    // Six fields and two actions in a dialog, at the largest setting: a dialog
    // is built above the page, so it inherits nothing from the layout below it
    // and has to be measured where it opens.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    // The scaler sits above the app: a dialog is built in an overlay above the
    // home widget, which is exactly what the comment at the top of this case
    // says and what the placement below it did not do - so the case measured a
    // 1x dialog while asserting 2x.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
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
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-actions-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Edit tags')).last);
    await tester.pumpAndSettle();
    expect(
      MediaQuery.textScalerOf(tester.element(find.byType(TextField).first))
          .scale(10),
      closeTo(20, 0.01),
      reason: 'the 2x scale did not arrive on the edit-tags dialog',
    );

    final fields = find.byType(TextField);
    expect(fields, findsWidgets, reason: 'the dialog drew no fields at 2x');
    final screen = tester.getRect(find.byType(MaterialApp));
    for (final element in fields.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      // ignore: avoid_print
      print('2x edit-tags field: ${rect.width} x ${rect.height} at '
          '${rect.left},${rect.top}');
      expect(rect.left, greaterThanOrEqualTo(screen.left - 0.5),
          reason: 'a tag field starts off the left edge at 2x');
      expect(rect.right, lessThanOrEqualTo(screen.right + 0.5),
          reason: 'a tag field runs off the right edge at 2x');
      expect(rect.top, greaterThanOrEqualTo(screen.top - 0.5),
          reason: 'a tag field starts above the screen at 2x');
    }
    expect(tester.takeException(), isNull,
        reason: 'the edit-tags dialog overflowed at 2x');
  });

  testWidgets('the settings sheet holds at 2x', (tester) async {
    // The sheet a person opens to change things, at the largest setting the app
    // supports. Its rows are a title and a subtitle each, so it is where a large
    // setting shows first: a row that does not grow clips its own text, and a
    // row wider than the sheet runs off the edge where nobody can reach it.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    // The scaler sits above the app for the same reason as the up-next case:
    // a modal is built by the navigator, above the home widget, so a MediaQuery
    // under the app never reaches the sheet, and this case was measuring a 1x
    // sheet while asserting 2x.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(
            backend: FakeBackend(),
            persist: false,
            initialTracks: demoTracks(),
            frame: FakeFramePort(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('Settings')));
    await tester.pumpAndSettle();
    expect(
      MediaQuery.textScalerOf(tester.element(find.byType(BottomSheet))).scale(10),
      closeTo(20, 0.01),
      reason: 'the 2x scale did not arrive on the settings sheet',
    );

    // The sheet is a list of rows; the ones on screen are the ones to measure.
    final rows = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(ListTile),
    );
    expect(rows, findsWidgets, reason: 'the settings sheet drew no rows at all');
    final screen = tester.getRect(find.byType(MaterialApp));
    var measured = 0;
    for (final element in rows.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      // ignore: avoid_print
      print('2x settings row: ${rect.width} x ${rect.height} at ${rect.left}');
      expect(rect.left, greaterThanOrEqualTo(screen.left - 0.5),
          reason: 'a settings row starts ${screen.left - rect.left} px off the '
              'left of the screen at 2x');
      expect(rect.right, lessThanOrEqualTo(screen.right + 0.5),
          reason: 'a settings row ends ${rect.right - screen.right} px off the '
              'right of the screen at 2x');
      measured++;
    }
    expect(measured, greaterThan(0));
    expect(tester.takeException(), isNull,
        reason: 'the settings sheet overflowed at 2x');
    // The row that says how to open in the tray is in this sheet, so a person
    // reading it at 2x is reading the feature that came with the fix.
    expect(find.byKey(const ValueKey('start-hidden-flag')), findsOneWidget);
  });

  testWidgets('now-playing and the equalizer hold together at 2x',
      (tester) async {
    // The two screens with fixed heights: the lyrics band on now-playing, the
    // 190 tall band row in the equalizer. Both are measured at 2x, where the
    // numbers differ from the ones the layout was drawn for, and the scale is
    // asserted to have arrived first.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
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
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: Scaffold(
          body: NowPlayingPage(
            engine: e,
            changes: ValueNotifier(0),
            position: ValueNotifier(const Duration(seconds: 5)),
            duration: ValueNotifier(const Duration(minutes: 3)),
            palette: modernPalette,
            lyricsLoader: (_) async => null,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        MediaQuery.textScalerOf(tester.element(find.byType(NowPlayingPage)))
            .scale(10),
        closeTo(20, 0.01),
        reason: 'the 2x scale did not arrive on the now-playing screen');

    final cover = tester.getRect(find.byType(Image).first);
    final screen = tester.getRect(find.byType(NowPlayingPage));
    // ignore: avoid_print
    print('2x now-playing: cover ${cover.height} tall at y ${cover.top}, '
        'screen ${screen.height} tall');
    // The cover rule already caps itself at 2x (it is computed from the space
    // left, not from the text size), so what this holds is that the cap still
    // lands on the screen rather than off the bottom of it.
    expect(cover.bottom, lessThanOrEqualTo(screen.bottom + 1),
        reason: 'at 2x the cover runs to y ${cover.bottom} on a ${screen.height} '
            'tall screen: it is drawn off the bottom');
    expect(tester.takeException(), isNull);

    // The equalizer's ten band labels, at 2x, inside the sheet and in order.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: Scaffold(
          body: GxEqSheet(engine: e, palette: modernPalette, onChanged: () {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final sheet = tester.getRect(find.byType(GxEqSheet));
    final labels = ['60', '170', '310', '600', '1K', '3K', '6K', '12K', '14K', '16K'];
    var previous = -1.0;
    for (final l in labels) {
      final r = tester.getRect(find.text(l).first);
      expect(r.left, greaterThanOrEqualTo(sheet.left - 1),
          reason: 'the $l label at 2x starts at ${r.left}, outside the sheet');
      expect(r.right, lessThanOrEqualTo(sheet.right + 1),
          reason: 'the $l label at 2x ends at ${r.right}, outside the sheet');
      expect(r.center.dx, greaterThan(previous),
          reason: 'the band labels at 2x are out of order at $l');
      previous = r.center.dx;
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the library carries a 2x setting', (tester) async {
    // The library's own row is the one with a subtitle as well as a title, so
    // it is the tallest row in the app and the one a large setting is most
    // likely to squeeze.
    GxL10n.lang = GxLang.en;
    const size = Size(420, 820);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary()
      ..entries['/m/a.mp3'] = GxEntry('/m/a.mp3', 'Blue Hour',
          artist: 'Gexo Quartet', durationMs: 221000)
      ..favorites.add('/m/a.mp3');
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(2.0),
        ),
        child: LibraryPage(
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
    expect(
        MediaQuery.textScalerOf(tester.element(find.byType(LibraryPage)))
            .scale(10),
        closeTo(20, 0.01),
        reason: 'the 2x scale did not arrive on the library');
    // At 2x the tab strip scrolls, so the tab is brought into view before it is
    // tapped - the same thing a person does, and without it the tap lands on
    // nothing and the list is never built.
    final favTab = find.text(tr('Favorites')).first;
    await tester.ensureVisible(favTab);
    await tester.pumpAndSettle();
    await tester.tap(favTab);
    await tester.pumpAndSettle();

    final row = tester.getRect(find.byType(ListTile).first);
    final title = tester.getRect(find.text('Blue Hour').first);
    final artist = tester.getRect(find.text('Gexo Quartet').first);
    final lines = title.height + artist.height;
    // ignore: avoid_print
    print('2x library: row ${row.height}, title ${title.height}, '
        'artist ${artist.height}, both lines $lines');
    // The row must carry both of its lines at the drawn size. A row that is
    // shorter than its two lines clips them, and clipping is exactly what a
    // person at a large setting would see - so the two numbers are compared
    // rather than the title being compared with a row that always contains it.
    expect(row.height, greaterThanOrEqualTo(lines),
        reason: 'at 2x the library row is ${row.height} tall but its two lines '
            'need $lines (title ${title.height}, artist ${artist.height})');
    expect(tester.takeException(), isNull,
        reason: 'the library row overflowed at 2x');
  });
}
