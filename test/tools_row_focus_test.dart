import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/ui/gx_button.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The tools row - speed, sleep, A-B - sits in the scaffold's bottom bar, which
/// is outside the traversal group the seek row sets up. Measured on the page
/// before this change: its two chips were focusable nodes with no order above
/// them, so the keyboard could not reach a sleep timer or an A-B loop at all.
///
/// What is asserted is the declared order, not the walk: an order number above
/// each chip. A tab walk on a tree this size reaches things for reasons that
/// have nothing to do with the numbers, which is how a test that passed with its
/// fix removed got caught earlier tonight.
void main() {
  setUpAll(loadTestFonts);

  List<double> ordersAbove(WidgetTester tester, Finder f) {
    final el = tester.element(f);
    final out = <double>[];
    el.visitAncestorElements((a) {
      final w = a.widget;
      if (w is FocusTraversalOrder && w.order is NumericFocusOrder) {
        out.add((w.order as NumericFocusOrder).order);
      }
      return true;
    });
    return out;
  }

  testWidgets('the tools row chips declare their place in the order',
      (tester) async {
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

    final speed = find.byWidgetPredicate(
        (w) => w is PopupMenuButton && w.tooltip == 'Playback speed',
        description: 'the speed chip');
    final sleep = find.text('Sleep');
    final loop = find.text('A-B');

    expect(speed, findsOneWidget);
    expect(sleep, findsOneWidget);
    expect(loop, findsOneWidget);

    expect(ordersAbove(tester, speed),
        contains(FocusSlots.playerControlSpeed.toDouble()),
        reason: 'the speed chip has no declared slot');
    expect(ordersAbove(tester, sleep),
        contains(FocusSlots.playerControlSleep.toDouble()),
        reason: 'the sleep chip has no declared slot, so the keyboard cannot '
            'reach the sleep timer');
    expect(ordersAbove(tester, loop),
        contains(FocusSlots.playerControlLoop.toDouble()),
        reason: 'the A-B chip has no declared slot');
  });

  for (final width in [420.0, 1200.0]) {
    testWidgets('sleep choices stay beside the chip at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final shot = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(backend: FakeBackend(), persist: false),
        ),
      ));
      await tester.pumpAndSettle();
      final chip = tester.getRect(find.byIcon(Icons.bedtime));
      await tester.tap(find.byIcon(Icons.bedtime));
      await tester.pumpAndSettle();
      final items = find.byType(PopupMenuItem<int>);
      expect(items, findsNWidgets(7));
      final menu = tester.getRect(items.first)
          .expandToInclude(tester.getRect(items.last));
      expect(menu.left, lessThan(chip.right));
      expect(menu.right, greaterThan(chip.left));
      expect(menu.bottom, greaterThan(chip.top),
          reason: 'the menu at ${menu.bottom} must stay near the chip at ${chip.top}');
      final dir = Platform.environment['SHOTS_DIR'];
      if (dir != null) {
        await savePng(tester, shot, p.join(dir, 'sleep_menu_${width.toInt()}.png'));
      }
    });
  }

  testWidgets('the Arabic sleep menu can cancel a timer at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final language = GxL10n.lang;
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = language);
    final shot = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: shot,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(backend: FakeBackend(), persist: false),
      ),
    ));
    await tester.pumpAndSettle();
    final chip = find.byIcon(Icons.bedtime);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    // Arabic inflects the count: 3 to 10 take the plural, 11 and up the
    // singular. Each preset is read by the words actually drawn for it.
    const presetText = {
      5: 'الإيقاف بعد 5 دقائق',
      10: 'الإيقاف بعد 10 دقائق',
      15: 'الإيقاف بعد 15 دقيقة',
      30: 'الإيقاف بعد 30 دقيقة',
      45: 'الإيقاف بعد 45 دقيقة',
      60: 'الإيقاف بعد 60 دقيقة',
      90: 'الإيقاف بعد 90 دقيقة',
    };
    for (final e in presetText.entries) {
      expect(find.text(e.value), findsOneWidget,
          reason: 'the ${e.key} minute preset says its own plural');
    }
    final first = find.text(presetText[5]!);
    expect(Directionality.of(tester.element(first)), TextDirection.rtl);
    await tester.tap(first);
    await tester.pumpAndSettle();

    await tester.tap(chip);
    await tester.pumpAndSettle();
    final cancel = find.text(tr('Cancel sleep timer'));
    expect(Directionality.of(tester.element(cancel)), TextDirection.rtl);
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    expect(cancel.hitTestable(), findsOneWidget);
    final dir = Platform.environment['SHOTS_DIR'];
    if (dir != null) {
      await savePng(tester, shot, p.join(dir, 'sleep_menu_ar_2x.png'));
    }
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(cancel, findsNothing, reason: 'the timer was cancelled');
  });

  // A running timer's countdown is the sleep chip's state. It used to be
  // dropped with the other words when the row ran short, which left the number
  // nowhere on screen - and the chip's colour alone cannot say how long is
  // left. Measured at 2x text, where the row gives up its words: 360x480 in
  // Arabic drew no countdown at all once the timer started.
  for (final width in [320.0, 360.0]) {
    testWidgets('a running countdown stays on screen at 2x text, $width wide', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final language = GxL10n.lang;
      GxL10n.lang = GxLang.ar;
      addTearDown(() => GxL10n.lang = language);
      final shot = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PlayerPage(backend: FakeBackend(), persist: false),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bedtime));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الإيقاف بعد 5 دقائق'));
      await tester.pumpAndSettle();

      final countdown = find.descendant(
        of: find
            .ancestor(
              of: find.byIcon(Icons.bedtime),
              matching: find.byType(Row),
            )
            .first,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Text && RegExp(r'^\d:\d\d$').hasMatch(w.data ?? ''),
        ),
      );
      expect(countdown, findsOneWidget,
          reason: 'the timer is running, so its countdown is drawn');
      expect(countdown.hitTestable(), findsOneWidget);
      final rect = tester.getRect(countdown);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(width));
      expect(tester.takeException(), isNull,
          reason: 'the row still stayed in one run, so nothing overflowed');
      final dir = Platform.environment['SHOTS_DIR'];
      if (dir != null) {
        await savePng(tester, shot, p.join(dir, 'countdown_${width.toInt()}.png'));
      }
    });
  }

  // A menu row that grows with the text but clips it, or that ellipsizes it,
  // hides a number the person opened the menu to read. Measured at 2x text on a
  // phone: every row drew its words in full and was tall enough for them, in
  // both languages, so this holds the state rather than reporting a defect.
  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('the sleep menu draws every preset in full at 2x, ${lang.name}',
        (tester) async {
      tester.view.physicalSize = const Size(360, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final language = GxL10n.lang;
      GxL10n.lang = lang;
      addTearDown(() => GxL10n.lang = language);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(backend: FakeBackend(), persist: false),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bedtime));
      await tester.pumpAndSettle();
      for (final m in [5, 10, 15, 30, 45, 60, 90]) {
        final word = find.text(trSleepDelay(m));
        expect(word, findsOneWidget, reason: 'the $m minute preset is drawn');
        final text = tester.renderObject<RenderParagraph>(word);
        expect(text.didExceedMaxLines, isFalse,
            reason: 'the $m minute preset is not ellipsized');
        final row = tester.getRect(
          find
              .ancestor(of: word, matching: find.byType(PopupMenuItem<int>))
              .first,
        );
        expect(
          text.size.height,
          lessThanOrEqualTo(row.height),
          reason: 'the $m minute row is tall enough for its own words',
        );
      }
    });
  }

  // A timer that quietly resets when the person changes track is worse than no
  // timer: it promises thirty minutes of music and then plays all night.
  // Measured: the countdown carried on across a skip (3:59 before, 3:59 after,
  // 2:58 a minute later) and cleared itself when it ran out.
  for (final lang in [GxLang.en, GxLang.ar]) {
    testWidgets('a running timer survives a track change, ${lang.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final language = GxL10n.lang;
      GxL10n.lang = lang;
      addTearDown(() => GxL10n.lang = language);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ));
      await tester.pumpAndSettle();
      String chipWord() {
        final row = find
            .ancestor(of: find.byIcon(Icons.bedtime), matching: find.byType(Row))
            .first;
        final words =
            find.descendant(of: row, matching: find.byType(Text)).evaluate();
        return words.isEmpty ? '' : (words.first.widget as Text).data ?? '';
      }

      await tester.tap(find.byIcon(Icons.bedtime));
      await tester.pumpAndSettle();
      await tester.tap(find.text(trSleepDelay(5)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(chipWord(), '3:59', reason: 'one minute of a five minute timer');

      await tester.tap(find.byIcon(Icons.skip_next).first);
      await tester.pumpAndSettle();
      expect(chipWord(), '3:59',
          reason: 'skipping a track did not reset the timer');

      await tester.pump(const Duration(minutes: 1));
      expect(chipWord(), '2:58', reason: 'the timer kept counting after the skip');

      await tester.pump(const Duration(minutes: 3, seconds: 30));
      await tester.pumpAndSettle();
      expect(chipWord(), tr('Sleep'),
          reason: 'the chip is back to its idle word when the timer runs out');
    });
  }

  testWidgets('the speed button announces the selected playback rate', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fake = FakeBackend();
    try {
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(backend: fake, persist: false),
      ));
      await tester.pumpAndSettle();
      SemanticsNode speedButton() => semanticsSaying(
        tester,
        (data) => data.label == 'Playback speed' &&
            data.hasAction(SemanticsAction.tap),
        what: 'the actionable playback speed button',
      );
      final speed = speedButton();
      expect(speed.getSemanticsData().value, '1x');
      semanticsOwnerOf(tester).performAction(speed.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(fake.speed, 1.5);
      expect(speedButton().getSemanticsData().value, '1.5x');
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the loop button keeps its name through all three states', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final fake = FakeBackend();
    try {
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(backend: fake, persist: false),
      ));
      await tester.pumpAndSettle();
      SemanticsNode loopButton() => semanticsSaying(tester,
          (data) => data.label == 'A-B loop', what: 'the A-B loop button');
      Future<void> tap() async {
        final button = loopButton();
        expect(button.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        semanticsOwnerOf(tester).performAction(button.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
      }

      const a = Duration(seconds: 10);
      const b = Duration(seconds: 20);
      // A press answers now: the notice names the point it set and what is left
      // to do. It is pumped out after each one because a notice is a timer, and
      // a case that ends with one pending fails on the timer rather than on the
      // chip.
      Future<void> noticeGone() async {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }

      fake.emitPosition(a);
      await tester.pump();
      expect(loopButton().getSemanticsData().value, 'Off');
      await tap();
      expect(loopButton().getSemanticsData().value, 'A set');
      expect(fake.loopB, isNull);
      expect(
          find.text(tr('Loop starts at {} - play on, then press A-B at the end of the section')
              .replaceFirst('{}', '0:10')),
          findsOneWidget,
          reason: 'the press that sets A says where A is and what is left');
      await noticeGone();

      fake.emitPosition(b);
      await tester.pump();
      await tap();
      expect(loopButton().getSemanticsData().value, 'A-B on');
      expect(fake.loopA, a);
      expect(fake.loopB, b);
      expect(
          find.text(tr('Looping from {} to {} - press A-B to cancel')
              .replaceFirst('{}', '0:10')
              .replaceFirst('{}', '0:20')),
          findsOneWidget,
          reason: 'the press that arms the loop says which section is looping');
      await noticeGone();

      await tap();
      expect(loopButton().getSemanticsData().value, 'Off');
      expect(fake.loopA, isNull);
      expect(fake.loopB, isNull);
      expect(find.text(tr('Loop cleared')), findsOneWidget,
          reason: 'the press that clears it says so');
      await noticeGone();
    } finally {
      handle.dispose();
    }
  });

  testWidgets('the A-B chip says what it is doing in Arabic, not in English', (
    tester,
  ) async {
    // The chip had English literals on a screen that speaks Arabic: "A set" and
    // "A-B on" stayed English whatever the language. The feature's own name
    // stays a symbol; the state is said in the person's language.
    GxL10n.lang = GxLang.ar;
    addTearDown(() => GxL10n.lang = GxLang.en);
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
    expect(find.text('A-B'), findsOneWidget,
        reason: 'the feature\'s name is a symbol, not a sentence');
    await tester.tap(find.text('A-B'));
    await tester.pumpAndSettle();
    expect(find.text(tr('A set')), findsOneWidget,
        reason: 'the first press sets A, and says so in Arabic');
    expect(find.text('A set'), findsNothing);
    // One press is enough to prove the literal is translated; the closed-loop
    // state is the same line of code one press further, and its Arabic entry is
    // covered by the catalogue test.
    expect(find.text(tr('A set')), findsOneWidget,
        reason: 'the first press sets A, and says so in Arabic');
    expect(find.text('A set'), findsNothing);
    // The notice the press raises leaves on its own; the case is pumped past it
    // so it ends on the chip rather than on a pending timer.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
