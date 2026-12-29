import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/library.dart';
import 'package:gexoplayer/core/lyrics.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/eq_sheet.dart';
import 'package:gexoplayer/ui/library_page.dart';
import 'package:gexoplayer/ui/now_playing_page.dart';
import 'package:gexoplayer/ui/player_page.dart';
import 'package:gexoplayer/ui/theme.dart';

import 'support.dart';

/// What mirrors in Arabic and what does not.
///
/// "Mirror everything" is wrong, and so is "mirror nothing": the answer differs
/// per control. This file names each one and says which side it belongs on, so a
/// later change that flips the wrong thing - or stops flipping the right one -
/// fails with the control's name in the message.
///
/// The rule now, and it is his: the playback controls never mirror. Previous
/// stays on the left and next on the right, the same as any English player, in
/// both languages, and a timeline runs left to right. Only text and list rows
/// take the reader direction. So there are two kinds:
///   text and list rows - reading order, so the first item sits at the right
///                    edge in Arabic: the tab strip, the list rows, the app
///                    bar's actions.
///   the player       - English and physical in every language: the transport
///                    and its skip glyphs, the seek and volume sliders, and
///                    the tools row under the seek bar.
///
/// The glyphs carry the same distinction in their own data: Material marks the
/// ones that flip with `matchTextDirection`, and a glyph that is marked by
/// mistake turns the wrong way in the one language this app is written for.
/// The horizontal scale a glyph is drawn with: 1.0 as it comes, -1.0 turned.
/// Read off the Transform the wrapper puts above the Icon, so a glyph drawn
/// straight and one turned are told apart by the tree, not by a flag a test
/// could set and a widget could ignore.
double glyphScaleX(WidgetTester tester, IconData icon) {
  final el = find
      .byWidgetPredicate((w) => w is Icon && w.icon == icon)
      .evaluate()
      .first;
  var sx = 1.0;
  el.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Transform) {
      sx = w.transform.storage[0];
      return false;
    }
    return true;
  });
  return sx;
}

void main() {
  setUpAll(loadTestFonts);

  tearDown(() => GxL10n.lang = GxLang.en);

  Future<void> pumpPlayer(WidgetTester tester, GxLang lang) async {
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
  }

  Future<void> pumpLibrary(WidgetTester tester, GxLang lang) async {
    GxL10n.lang = lang;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final lib = GxLibrary()..favorites.add('/demo/blue_hour.mp3');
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
  }

  Future<void> pumpNowPlaying(WidgetTester tester, GxLang lang,
      {String? lyrics}) async {
    GxL10n.lang = lang;
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final engine = AudioEngine(
      backend: FakeBackend(),
      onChanged: () {},
      checkFiles: false,
    );
    engine.playlist.add(demoTracks(
      cover: File('test/fixtures/cover.png').readAsBytesSync(),
    ));
    await tester.pumpWidget(MaterialApp(
      home: NowPlayingPage(
        engine: engine,
        changes: ValueNotifier(0),
        position: ValueNotifier(const Duration(seconds: 5)),
        duration: ValueNotifier(const Duration(minutes: 3)),
        palette: modernPalette,
        lyricsLoader:
            lyrics == null ? null : (_) async => GxLyrics.parse(lyrics),
      ),
    ));
    if (lyrics != null) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 300)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> pumpLibraryTracks(WidgetTester tester, GxLang lang) async {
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
  }

  Rect rectOf(WidgetTester tester, String tooltip) =>
      tester.getRect(find.byTooltip(tooltip).first);

  testWidgets('the transport keeps the English order in both languages', (
    tester,
  ) async {
    // His words: previous stays on the left and next on the right, the same as
    // any English player, and only text and list rows follow the right-to-left
    // direction. This row used to mirror in Arabic on the reading-order
    // argument, which put rewind under the thumb that expects forward.
    await pumpPlayer(tester, GxLang.en);
    final prev = rectOf(tester, 'Previous');
    final next = rectOf(tester, 'Next');
    expect(prev.left, lessThan(next.left),
        reason: 'in English previous comes before next on the screen');

    await pumpPlayer(tester, GxLang.ar);
    final prevAr = rectOf(tester, 'السابق');
    final nextAr = rectOf(tester, 'التالي');
    expect(prevAr.left, lessThan(nextAr.left),
        reason: 'Arabic: previous still sits to the left of next - the '
            'transport does not mirror, it is pinned');
    expect(prevAr.right, lessThanOrEqualTo(nextAr.left),
        reason: 'the two buttons must not overlap after the direction change');
  });

  testWidgets('the tab strip starts at the right edge in Arabic', (tester) async {
    await pumpLibrary(tester, GxLang.en);
    final enFirst = tester.getRect(find.byType(Tab).at(0));
    final enSecond = tester.getRect(find.byType(Tab).at(1));
    expect(enFirst.left, lessThan(enSecond.left));

    await pumpLibrary(tester, GxLang.ar);
    final arFirst = tester.getRect(find.byType(Tab).at(0));
    final arSecond = tester.getRect(find.byType(Tab).at(1));
    expect(arFirst.right, greaterThan(arSecond.right),
        reason: 'the first tab belongs at the right edge in Arabic, and the '
            'second to its left: the strip reads in the reader direction');
    expect(arFirst.right, greaterThan(300),
        reason: 'the first tab is not at the right edge at all: it ends at '
            '${arFirst.right} on a 420-wide screen');
  });

  testWidgets('the app bar actions sit on the left in Arabic', (tester) async {
    await pumpLibrary(tester, GxLang.en);
    final en = tester.getRect(find.byKey(const ValueKey('lib-search')));
    expect(en.left, greaterThan(210), reason: 'English: the action is on the '
        'right half of the bar, and this one starts at ${en.left}');

    await pumpLibrary(tester, GxLang.ar);
    final ar = tester.getRect(find.byKey(const ValueKey('lib-search')));
    expect(ar.right, lessThan(210),
        reason: 'Arabic: the action mirrors to the left half, and this one ends '
            'at ${ar.right}');
  });

  test('the glyphs that flip are marked and the ones that must not are not', () {
    // Named one at a time, because the answer differs per glyph. A play triangle
    // and a repeat loop are the same shape in both languages; an arrow that
    // points along the text does not.
    const flips = {
      'arrow_back': Icons.arrow_back,
      'chevron_right': Icons.chevron_right,
      'chevron_left': Icons.chevron_left,
    };
    const stays = {
      'play_arrow': Icons.play_arrow,
      'pause': Icons.pause,
      'shuffle': Icons.shuffle,
      'repeat': Icons.repeat,
    };
    for (final e in flips.entries) {
      expect(e.value.matchTextDirection, isTrue,
          reason: '${e.key} points along the text, so it has to turn with it');
    }
    for (final e in stays.entries) {
      expect(e.value.matchTextDirection, isFalse,
          reason: '${e.key} is the same shape in both languages: flipping it '
              'would show a rewind triangle where forward belongs');
    }
    // The two Material gets wrong for a transport, and the reason they are
    // drawn through GxDirectionalIcon instead of Icon.
    for (final e in {
      'skip_previous': Icons.skip_previous,
      'skip_next': Icons.skip_next,
    }.entries) {
      expect(e.value.matchTextDirection, isFalse,
          reason: '${e.key} is marked non-directional by Material, so Icon will '
              'not turn it: it has to go through GxDirectionalIcon, and this '
              'assertion is what stops it going back to a bare Icon');
    }
  });

  testWidgets('the skip glyphs keep the turn they were drawn with', (
    tester,
  ) async {
    // Material marks these two non-directional, and the app used to turn them
    // in Arabic to match a mirrored row. With the row pinned there is nothing
    // to match: a turned glyph would now point away from the button's meaning.
    await pumpPlayer(tester, GxLang.en);
    expect(glyphScaleX(tester, Icons.skip_previous), 1.0,
        reason: 'English: the glyph is drawn as it comes');
    expect(glyphScaleX(tester, Icons.skip_next), 1.0);

    await pumpPlayer(tester, GxLang.ar);
    expect(glyphScaleX(tester, Icons.skip_previous), 1.0,
        reason: 'Arabic: previous is on the left, so its glyph points left, the '
            'way it is drawn');
    expect(glyphScaleX(tester, Icons.skip_next), 1.0,
        reason: 'Arabic: next is on the right and points right');
  });

  testWidgets('the seek bar and the transport are both pinned', (
    tester,
  ) async {
    // Two answers on one screen, and since his rule they are the same answer:
    // the timeline is physical, and the transport keeps the English order
    // whatever the language. Read from the tree the controls are built in, so
    // removing either pin fails here.
    final slider = find.byKey(const ValueKey('np-seek-slider'));

    await pumpNowPlaying(tester, GxLang.en);
    expect(Directionality.of(tester.element(slider)), TextDirection.ltr);
    expect(Directionality.of(tester.element(find.byTooltip(tr('Previous')).first)),
        TextDirection.ltr);

    await pumpNowPlaying(tester, GxLang.ar);
    expect(Directionality.of(tester.element(slider)), TextDirection.ltr,
        reason: 'the seek bar must stay left-to-right in Arabic: a timeline is '
            'physical, and a mirrored one makes a drag to the right go '
            'backwards');
    expect(Directionality.of(tester.element(find.byTooltip('السابق').first)),
        TextDirection.ltr,
        reason: 'the transport is pinned too: the playback controls never '
            'mirror, and only text and list rows take the reader direction');
  });

  testWidgets('the now-playing transport keeps the English order too', (
    tester,
  ) async {
    // The same rule on the second screen that carries a transport. It used to
    // take the reader direction to agree with the player page, and the player
    // page has now moved to the English order: two screens disagreeing about
    // one row is the defect, and this is the test that owns the second use.
    await pumpNowPlaying(tester, GxLang.en);
    final enPrev = rectOf(tester, 'Previous');
    final enNext = rectOf(tester, 'Next');
    expect(enPrev.left, lessThan(enNext.left),
        reason: 'English: previous comes before next on the now-playing screen');
    expect(glyphScaleX(tester, Icons.skip_previous), 1.0,
        reason: 'English: the now-playing glyph is drawn as it comes');
    expect(glyphScaleX(tester, Icons.skip_next), 1.0);

    await pumpNowPlaying(tester, GxLang.ar);
    final arPrev = rectOf(tester, 'السابق');
    final arNext = rectOf(tester, 'التالي');
    expect(arPrev.left, lessThan(arNext.left),
        reason: 'Arabic: previous is still to the left of next, at '
            '${arPrev.left} against ${arNext.left}');
    expect(glyphScaleX(tester, Icons.skip_previous), 1.0,
        reason: 'Arabic: previous is on the left and its glyph points left');
    expect(glyphScaleX(tester, Icons.skip_next), 1.0,
        reason: 'Arabic: next is on the right and its glyph points right');
  });

  testWidgets('the lyrics band centres its lines in Arabic', (tester) async {
    // The band centres every line, so it has no start edge to mirror: the
    // answer to "does the lyrics band align the same way in Arabic" is that it
    // centres in both languages by construction, and this is the assertion that
    // keeps it that way. The band scrolls vertically, and no reading direction
    // turns a vertical scroll. A line that is not centred is what a mirrored
    // layout would produce if someone start-aligned it in one language only.
    const ar = '[00:00.00]أغنية الصباح الباكر\n'
        '[00:05.00]الطريق السريع قبل أن يزول اللون\n';
    await pumpNowPlaying(tester, GxLang.ar, lyrics: ar);

    final band = tester.getRect(find.byType(ListView).first);
    for (final line in [
      'أغنية الصباح الباكر',
      'الطريق السريع قبل أن يزول اللون',
    ]) {
      final r = tester.getRect(find.text(line));
      expect((r.center.dx - band.center.dx).abs(), lessThan(1.5),
          reason: 'the line "$line" is not centred in the band: its centre is '
              'at ${r.center.dx} against the band centre at ${band.center.dx}');
    }
  });

  testWidgets('the volume slider is pinned like the seek bar', (tester) async {
    // Loud is to the right in every language: volume is a physical quantity, the
    // same rule as the timeline. The pin lives in the control, so this reads the
    // ambient direction the slider is built in.
    await pumpPlayer(tester, GxLang.ar);
    expect(
        Directionality.of(
            tester.element(find.byKey(const ValueKey('volume-slider')))),
        TextDirection.ltr,
        reason: 'the volume slider must stay left-to-right in Arabic: a mirrored '
            'one makes dragging right turn the volume down');
    expect(Directionality.of(tester.element(find.byTooltip('السابق').first)),
        TextDirection.ltr,
        reason: 'and the transport beside it is pinned the same way: the '
            'playback controls never mirror, only text and list rows do');
  });

  testWidgets('a queue row leads from the right edge in Arabic', (tester) async {
    // A queue row is three pieces: the art, the name, and the trailing group
    // (duration and the actions menu). The row is reading order, so the art
    // leads from the reader's start edge and the trailing group sits at the far
    // end. Measured on the rendered rects, because a ListTile gets this from the
    // ambient direction and a single pin anywhere above it takes it away.
    Rect rowPart(WidgetTester tester) => tester.getRect(
        find.byKey(const ValueKey('queue-body')));

    await pumpPlayer(tester, GxLang.en);
    final enBody = rowPart(tester);
    final enArt = tester.getRect(find
        .descendant(
            of: find.byKey(const ValueKey('queue-body')),
            matching: find.byType(Image))
        .first);
    final enMenu =
        tester.getRect(find.byKey(const ValueKey('track-actions-0')));
    expect(enArt.left, lessThan(enBody.center.dx),
        reason: 'English: the art leads from the left edge');
    expect(enMenu.left, greaterThan(enBody.center.dx),
        reason: 'English: the actions sit at the right end of the row');

    await pumpPlayer(tester, GxLang.ar);
    final arBody = rowPart(tester);
    final arArt = tester.getRect(find
        .descendant(
            of: find.byKey(const ValueKey('queue-body')),
            matching: find.byType(Image))
        .first);
    final arMenu =
        tester.getRect(find.byKey(const ValueKey('track-actions-0')));
    expect(arArt.right, greaterThan(arBody.center.dx),
        reason: 'Arabic: the art leads from the right edge, and this one ends at '
            '${arArt.right} on a row centred at ${arBody.center.dx}');
    expect(arMenu.right, lessThan(arBody.center.dx),
        reason: 'Arabic: the actions move to the left end of the row, and this '
            'one ends at ${arMenu.right}');
    expect((arArt.right - arBody.right).abs(), lessThan((enArt.left - enBody.left).abs() + 12),
        reason: 'Arabic: the art keeps the same inset from the leading edge that '
            'it has in English, not a doubled one');
  });

  testWidgets('the queue badge keeps its gap from the duration in Arabic',
      (tester) async {
    // The badge sits at the row's start and the duration beside it: two numbers
    // that would read as one if they touched. The inset separating them was a
    // physical right inset, which in Arabic lands on the badge's outer side and
    // leaves the duration flush against it. Queued through the row's own menu,
    // because that is the only path that produces a badge.
    Future<void> queueSecondTrack(WidgetTester tester, GxLang lang) async {
      await pumpPlayer(tester, lang);
      await tester.tap(find.byKey(const ValueKey('track-actions-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('Play next')).last);
      await tester.pumpAndSettle();
    }

    await queueSecondTrack(tester, GxLang.en);
    final enBadge = tester.getRect(find.text('Q1'));
    final enDur = tester.getRect(find.text('4:12'));
    final enGap = enDur.left - enBadge.right;
    expect(enGap, greaterThan(4),
        reason: 'English: the badge and the duration are separated by '
            '${enGap}px, which is the inset the row declares');

    await queueSecondTrack(tester, GxLang.ar);
    final arBadge = tester.getRect(find.text('Q1'));
    final arDur = tester.getRect(find.text('4:12'));
    final arGap = arBadge.left - arDur.right;
    expect(arGap, closeTo(enGap, 0.5),
        reason: 'Arabic: the same inset has to separate the same two numbers, '
            'and here the gap is ${arGap}px against English\'s ${enGap}px - a '
            'physical right inset lands on the badge\'s outer side once the row '
            'turns around');
  });

  testWidgets('a library row leads from the right edge in Arabic',
      (tester) async {
    // The library's track row is the queue row's sibling: a name that leads and
    // a trailing group of duration, heart and overflow. Same rule, so the same
    // measurement - a ListTile takes the ambient direction, and one pin above it
    // puts the name back on the left in Arabic.
    // The first tab lists albums, so the rows are reached the way a person
    // reaches them: the favourites tab, which lists the track itself.
    await pumpLibraryTracks(tester, GxLang.en);
    await tester.tap(find.text(tr('Favorites')).first);
    await tester.pumpAndSettle();
    final enBody = tester.getRect(find.byType(ListView).first);
    final enTitle = tester.getRect(find.text('Blue Hour'));
    final enHeart = tester.getRect(find.byIcon(Icons.favorite));
    expect(enTitle.left, lessThan(enBody.center.dx),
        reason: 'English: the name leads from the left edge');
    expect(enHeart.left, greaterThan(enBody.center.dx),
        reason: 'English: the heart sits at the right end of the row');

    await pumpLibraryTracks(tester, GxLang.ar);
    await tester.tap(find.text(tr('Favorites')).first);
    await tester.pumpAndSettle();
    final arBody = tester.getRect(find.byType(ListView).first);
    final arTitle = tester.getRect(find.text('Blue Hour'));
    final arHeart = tester.getRect(find.byIcon(Icons.favorite));
    expect(arTitle.right, greaterThan(arBody.center.dx),
        reason: 'Arabic: the name leads from the right edge, and this one ends '
            'at ${arTitle.right} on a row centred at ${arBody.center.dx}');
    expect(arHeart.right, lessThan(arBody.center.dx),
        reason: 'Arabic: the trailing controls move to the left end, and this '
            'one ends at ${arHeart.right}');
  });

  testWidgets('the equalizer keeps its frequency axis and mirrors its header',
      (tester) async {
    // Two answers on one sheet. The frequency axis is physical: bass at the left
    // and treble at the right in every language, or the preamp ends up under the
    // treble. The header is reading order: the title leads and the switch sits
    // at the far end. The sheet is wrapped the way the app wraps its pages, so
    // the ambient direction here is the one the app gives it.
    Future<void> openEq(WidgetTester tester, GxLang lang) async {
      GxL10n.lang = lang;
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final e = AudioEngine(
        backend: FakeBackend(),
        onChanged: () {},
        checkFiles: false,
      );
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: GxL10n.rtl ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            body: GxEqSheet(engine: e, palette: modernPalette, onChanged: () {}),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await openEq(tester, GxLang.en);
    expect(tester.getRect(find.text('60')).left,
        lessThan(tester.getRect(find.text('170')).left),
        reason: 'English: the bands run low to high, left to right');

    await openEq(tester, GxLang.ar);
    expect(tester.getRect(find.text('60')).left,
        lessThan(tester.getRect(find.text('170')).left),
        reason: 'Arabic: the frequency axis stays physical, bass at the left and '
            'treble at the right; here 60 sits at '
            '${tester.getRect(find.text('60')).left} against 170 at '
            '${tester.getRect(find.text('170')).left}');
    final title = tester.getRect(find.text(tr('Equalizer')));
    final sw = tester.getRect(find.byType(Switch));
    expect(title.left, greaterThan(sw.left),
        reason: 'Arabic: the title leads from the right edge and the switch sits '
            'at the far end, but the title starts at ${title.left} against the '
            'switch at ${sw.left}');
  });
}
