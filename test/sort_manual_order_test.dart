import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';

/// The hand order is its own state, and a sort never overwrites it.
///
/// He reported the other thing: a list arranged by hand, one press on a sort,
/// and the arrangement gone with no way back. The unit cases pin the order
/// rules; the widget cases pin the two things a person can see - the menu says
/// which order is on, and the bar a sort raises carries the way back.
void main() {
  setUpAll(loadTestFonts);
  tearDown(() => GxL10n.lang = GxLang.en);

  GxTrack t(String name) => GxTrack('/m/$name.mp3', name)
    ..artist = name
    ..duration = Duration(seconds: 60);

  group('the hand order', () {
    test('is the order tracks were added in before anything is dragged', () {
      final p = GxPlaylist()..add([t('c'), t('a'), t('b')]);
      expect(p.manualOrder, ['/m/c.mp3', '/m/a.mp3', '/m/b.mp3']);
      expect(p.sort, isNull, reason: 'nothing has sorted it');
    });

    test('is written by a drag and left alone by a sort', () {
      final p = GxPlaylist()..add([t('a'), t('b'), t('c')]);
      p.move(0, 2); // a to the end
      expect(p.tracks.map((x) => x.title), ['b', 'c', 'a']);
      expect(p.manualOrder, ['/m/b.mp3', '/m/c.mp3', '/m/a.mp3']);

      p.sortBy(GxSort.title);
      expect(p.tracks.map((x) => x.title), ['a', 'b', 'c']);
      expect(p.manualOrder, ['/m/b.mp3', '/m/c.mp3', '/m/a.mp3'],
          reason: 'the sort overwrote the hand order');
      expect(p.sort, GxSort.title);
    });

    test('comes back exactly, and the selection stays on its track', () {
      final p = GxPlaylist()..add([t('a'), t('b'), t('c'), t('d')]);
      p.move(0, 3); // d, a, b, c -> no: a to the end
      p.index = 1;
      final playing = p.current;
      p.sortBy(GxSort.title);
      p.restoreManual();
      expect(p.tracks.map((x) => x.title), ['b', 'c', 'd', 'a']);
      expect(p.current, same(playing),
          reason: 'the selection moved off the track that was playing');
      expect(p.sort, isNull, reason: 'my order is a state, not a sort');
    });

    test('a drag after a sort is arranging by hand again', () {
      final p = GxPlaylist()..add([t('a'), t('b'), t('c')]);
      p.sortBy(GxSort.title);
      p.move(0, 2);
      expect(p.sort, isNull,
          reason: 'a sort left marked over an order changed by hand is a label '
              'that lies');
      expect(p.manualOrder, ['/m/b.mp3', '/m/c.mp3', '/m/a.mp3']);
    });

    test('keeps tracks the hand order has never seen', () {
      final p = GxPlaylist()..add([t('a'), t('b')]);
      p.sortBy(GxSort.title);
      p.add([t('c')]);
      p.restoreManual();
      expect(p.tracks.map((x) => x.title), ['a', 'b', 'c']);
    });

    test('drops a removed track and its place', () {
      final p = GxPlaylist()..add([t('a'), t('b'), t('c')]);
      p.removeAt(1);
      expect(p.manualOrder, ['/m/a.mp3', '/m/c.mp3']);
    });
  });

  group('the menu and the bar', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: PlayerPage(
          backend: FakeBackend(),
          persist: false,
          initialTracks: demoTracks(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
    }

    testWidgets('my order is the first sort row and is marked', (tester) async {
      await pump(tester);
      await openMenu(tester);
      expect(find.text(tr('My order')), findsOneWidget,
          reason: 'the way back to the hand order is not in the menu');
      // One check, on my order, because nothing else has been applied.
      expect(find.byIcon(Icons.check), findsOneWidget);
      final order = tester.getRect(find.text(tr('My order')));
      final title = tester.getRect(find.text(tr('Sort by title')));
      expect(order.top, lessThan(title.top),
          reason: 'my order sits below the sorts, where it is read last');
    });

    testWidgets('a sort raises a bar with the way back, and it works', (
      tester,
    ) async {
      await pump(tester);
      await openMenu(tester);
      await tester.tap(find.text(tr('Sort by title')));
      await tester.pumpAndSettle();

      expect(find.text(tr('Sorted by title')), findsOneWidget,
          reason: 'the bar does not say which order was applied');
      final back = find.widgetWithText(SnackBarAction, tr('My order'));
      expect(back, findsOneWidget,
          reason: 'a sort with no way back is the defect he reported');

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text(tr('Back to your own order')), findsOneWidget);
      // The notice is a timer; pump it out so the case ends on the list.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      await openMenu(tester);
      expect(find.byIcon(Icons.check), findsOneWidget,
          reason: 'the menu does not mark which order is on');
    });
  });
}
