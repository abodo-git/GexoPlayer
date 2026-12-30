import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/strings.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/core/tray.dart';


/// The tray icon and the window it hides.
///
/// No test here can see a tray icon: the icon is drawn by the Windows shell,
/// not by Flutter. What can be checked is every decision that puts something
/// on that icon or takes the window away - which menu a state produces, what
/// each line does to the player, and what the close button decides - and that
/// is what this file pins.

void main() {
  test('the tray icon is an ico, and it ships', () {
    // The bug he found: the tray registered, the tooltip appeared, and the
    // image slot was empty. tray_manager resolves the path correctly but loads
    // it with LoadImage(..., IMAGE_ICON, LR_LOADFROMFILE), which does not read a
    // PNG - the load returned NULL and the plugin still answered true. So the
    // file has to be an ico, and it has to be in the bundle.
    final icon = File('assets/tray_icon.ico');
    expect(icon.existsSync(), isTrue, reason: 'the ico must be in assets/');
    final head = icon.readAsBytesSync().take(4).toList();
    expect(head, [0, 0, 1, 0], reason: 'an .ico starts 00 00 01 00');
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('- assets/tray_icon.ico'));
  });


  tearDown(() => GxL10n.lang = GxLang.en);

  AudioEngine engineWith(FakeBackend backend, {int tracks = 2}) {
    final e = AudioEngine(
      onChanged: () {},
      backend: backend,
      checkFiles: false,
    );
    e.playlist.tracks.clear();
    for (var i = 0; i < tracks; i++) {
      e.playlist.tracks.add(GxTrack('/music/$i.mp3', 'Track $i'));
    }
    e.playlist.index = 0;
    return e;
  }

  group('the menu', () {
    test('a paused player offers play, a playing one offers pause', () {
      expect(
        gxTrayMenu(
          playing: false,
          canPrevious: true,
          canNext: true,
          windowVisible: true,
        ).first.label,
        'Play',
      );
      expect(
        gxTrayMenu(
          playing: true,
          canPrevious: true,
          canNext: true,
          windowVisible: true,
        ).first.label,
        'Pause',
      );
    });

    test('the skips are there only when the queue can move', () {
      final one = gxTrayMenu(
        playing: false,
        canPrevious: false,
        canNext: false,
        windowVisible: true,
      );
      expect(one.map((i) => i.action), [
        GxTrayAction.playPause,
        GxTrayAction.showHide,
        GxTrayAction.quit,
      ], reason: 'a menu never offers a button that does nothing');

      final many = gxTrayMenu(
        playing: false,
        canPrevious: true,
        canNext: true,
        windowVisible: true,
      );
      expect(many.map((i) => i.action), [
        GxTrayAction.playPause,
        GxTrayAction.previous,
        GxTrayAction.next,
        GxTrayAction.showHide,
        GxTrayAction.quit,
      ]);
    });

    test('hide/show says what it will do, and quit is always last', () {
      final up = gxTrayMenu(
        playing: false,
        canPrevious: false,
        canNext: false,
        windowVisible: true,
      );
      expect(up[up.length - 2].label, 'Hide to tray');
      expect(up.last.action, GxTrayAction.quit);
      expect(up.last.label, 'Quit');

      final down = gxTrayMenu(
        playing: false,
        canPrevious: false,
        canNext: false,
        windowVisible: false,
      );
      expect(down[down.length - 2].label, 'Show window');
    });

    test('the menu is in Arabic when the app is', () {
      GxL10n.lang = GxLang.ar;
      final m = gxTrayMenu(
        playing: true,
        canPrevious: true,
        canNext: true,
        windowVisible: false,
      );
      expect(m.first.label, 'إيقاف مؤقت');
      expect(m[1].label, 'السابق');
      expect(m[2].label, 'التالي');
      expect(m[3].label, 'إظهار النافذة');
      expect(m.last.label, 'خروج');
    });
  });

  group('the controller', () {
    test('nothing is published before the icon is up', () async {
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: FakeWindowPort());
      await c.refresh();
      expect(tray.menus, isEmpty);
    });

    test('starting puts the icon up and draws the menu once', () async {
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: FakeWindowPort());
      await c.start();
      expect(tray.shows, 1);
      expect(tray.menus.length, 1);
      expect(tray.lastActions.first, GxTrayAction.playPause);
    });

    test('the menu follows the engine', () async {
      final backend = FakeBackend();
      final engine = engineWith(backend);
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: FakeWindowPort());
      c.attach(engine);
      await c.start();
      expect(tray.lastMenu.first.label, 'Play');

      await engine.toggle();
      await c.refresh();
      expect(tray.lastMenu.first.label, 'Pause',
          reason: 'a playing player must offer pause, or the menu lies');
    });

    test('a menu line drives the player', () async {
      final backend = FakeBackend();
      final engine = engineWith(backend, tracks: 3);
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: FakeWindowPort());
      c.attach(engine);
      await c.start();

      await c.handle(GxTrayAction.playPause);
      expect(engine.playing, isTrue);

      await c.handle(GxTrayAction.next);
      expect(engine.playlist.index, 1);

      await c.handle(GxTrayAction.previous);
      expect(engine.playlist.index, 0);

      await c.handle(GxTrayAction.playPause);
      expect(engine.playing, isFalse);
    });

    test('hide/show moves the window and keeps the menu honest', () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      await c.start();

      await c.handle(GxTrayAction.showHide);
      expect(window.hides, 1);
      expect(window.visible, isFalse);
      expect(
        tray.lastMenu.firstWhere((i) => i.action == GxTrayAction.showHide).label,
        'Show window',
        reason: 'with the window down, the only way back has to say so',
      );

      await c.handle(GxTrayAction.showHide);
      expect(window.shows, 1);
      expect(window.visible, isTrue);
    });

    test('a click on the icon is the same as the hide/show line', () async {
      final window = FakeWindowPort();
      final c = GxTrayController(tray: FakeTrayIcon(), window: window);
      await c.start();
      await c.iconClicked();
      expect(window.visible, isFalse);
      await c.iconClicked();
      expect(window.visible, isTrue);
    });

    test('quit quits, and does not try to redraw afterwards', () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      await c.start();
      final before = tray.menus.length;
      await c.handle(GxTrayAction.quit);
      expect(window.quits, 1);
      expect(tray.menus.length, before,
          reason: 'a window on its way out has no menu left to draw');
    });
  });

  group('closing and hiding', () {
    test('the close button quits', () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      await c.start();

      await c.closeRequested();
      expect(window.quits, 1);
      expect(window.hides, 0);
    });

    test('the dash hides to the tray and leaves the app running', () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      await c.start();

      await c.hideToTray();
      expect(window.hides, 1);
      expect(window.quits, 0,
          reason: 'minimise is the tray, and the music keeps playing');
      expect(window.visible, isFalse);
    });

    test('quitting takes the tray icon down before the window goes', () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      await c.start();

      await c.quit();
      // A tray icon whose process exits without removing it is the ghost next
      // to the clock that outlives the app.
      expect(tray.disposed, isTrue);
      expect(window.quits, 1);
    });

    test('the menu quit and the close button are the same quit', () async {
      final a = FakeWindowPort();
      final b = FakeWindowPort();
      final trayA = FakeTrayIcon();
      final trayB = FakeTrayIcon();
      final viaMenu = GxTrayController(tray: trayA, window: a);
      final viaClose = GxTrayController(tray: trayB, window: b);
      await viaMenu.start();
      await viaClose.start();

      await viaMenu.handle(GxTrayAction.quit);
      await viaClose.closeRequested();

      expect(a.quits, 1);
      expect(b.quits, 1);
      expect(trayA.disposed, isTrue);
      expect(trayB.disposed, isTrue);
    });

    test('what a quit has to do first runs, and cannot block the exit',
        () async {
      final window = FakeWindowPort();
      final tray = FakeTrayIcon();
      final c = GxTrayController(tray: tray, window: window);
      var stopped = false;
      c.beforeQuit = () async {
        stopped = true;
        throw StateError('a failing save must not keep the app alive');
      };
      await c.start();
      await c.quit();

      expect(stopped, isTrue);
      expect(window.quits, 1);
      expect(tray.disposed, isTrue);
    });

    test('the close rule is one constant, so it reads the same everywhere', () {
      expect(gxCloseAction, GxCloseAction.quit);
    });
  });

  test('the tray is on the two desktops and not on the phone', () {
    expect(traySupportedOn('windows'), isTrue);
    expect(traySupportedOn('linux'), isTrue,
        reason: 'the Linux build carries an AppIndicator host and a png icon');
    expect(traySupportedOn('macos'), isTrue,
        reason: 'the macOS menu bar takes a png through tray_manager');
    expect(traySupportedOn('android'), isFalse);
  });
}
