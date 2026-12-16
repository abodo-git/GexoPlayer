import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/launch_args.dart';
import 'package:gexoplayer/core/media_session.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/track.dart';
import 'package:gexoplayer/ui/player_page.dart';

import 'support.dart';


void main() {
  late FakeBackend fake;
  late FakeSessionPort port;
  late AudioEngine e;
  late GxSessionBinder b;
  var now = DateTime(2026, 1, 1);
  setUpAll(loadTestFonts);

  setUp(() {
    now = DateTime(2026, 1, 1);
    fake = FakeBackend();
    port = FakeSessionPort();
    e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
    b = GxSessionBinder(e, port, now: () => now);
  });

  List<GxTrack> two() => [
    GxTrack('/a.mp3', 'A')..artist = 'X',
    GxTrack('/b.mp3', 'B'),
  ];

  test('publishes track, play state, and next/previous availability', () async {
    await e.addTracks(two());
    await b.sync();
    expect(port.last['track'], '/a.mp3');
    expect(port.last['artist'], 'X');
    expect(port.last['playing'], true);
    expect(port.last['canNext'], true);
  });

  test('does not republish when nothing the OS cares about changed', () async {
    await e.addTracks(two());
    await b.sync();
    final n = port.published.length;
    fake.emitPosition(const Duration(seconds: 1));
    await Future<void>.delayed(Duration.zero);
    now = now.add(const Duration(seconds: 1));
    await b.sync();
    expect(port.published.length, n);
  });

  test(
    'republishes on pause, track change, speed change and seek jump',
    () async {
      await e.addTracks(two());
      await b.sync();
      await e.toggle();
      await b.sync();
      expect(port.last['playing'], false);
      await e.next();
      await b.sync();
      expect(port.last['track'], '/b.mp3');
      await e.setSpeed(1.5);
      await b.sync();
      expect(port.last['speed'], 1.5);
      final n = port.published.length;
      fake.emitPosition(const Duration(seconds: 90));
      await Future<void>.delayed(Duration.zero);
      await b.sync();
      expect(port.published.length, n + 1);
      expect(port.last['position'], const Duration(seconds: 90));
    },
  );

  test('OS commands drive the engine', () async {
    await e.addTracks(two());
    await port.commands.pause();
    expect(fake.isPlaying, isFalse);
    await port.commands.play();
    expect(fake.isPlaying, isTrue);
    await port.commands.next();
    expect(fake.opened, '/b.mp3');
    await port.commands.previous();
    expect(fake.opened, '/a.mp3');
    await port.commands.seek(const Duration(seconds: 12));
    expect(fake.lastSeek, const Duration(seconds: 12));
    await port.commands.stop();
    expect(fake.isPlaying, isFalse);
    expect(fake.lastSeek, Duration.zero);
  });

  group('a queue that runs out', () {
    Future<void> finishLastTrack() async {
      await e.addTracks(two());
      await e.next(); // cue the last track
      await b.sync();
      expect(port.last['track'], '/b.mp3');
      fake.finishTrack();
      await Future<void>.delayed(Duration.zero);
      await b.sync();
    }

    test(
      'publishes completed, keeping the last track on the session',
      () async {
        await finishLastTrack();
        expect(port.last['completed'], true);
        expect(port.last['playing'], false);
        expect(port.last['track'], '/b.mp3');
      },
    );

    test('play from the notification goes back to ready', () async {
      await finishLastTrack();
      await port.commands.play();
      await b.sync();
      expect(port.last['completed'], false);
      expect(port.last['playing'], true);
    });

    test('a track that ends with another after it is not completed', () async {
      await e.addTracks(two());
      await b.sync();
      fake.finishTrack();
      await Future<void>.delayed(Duration.zero);
      await b.sync();
      expect(port.last['track'], '/b.mp3');
      expect(port.last['completed'], false);
    });

    test('repeat-all at the end is a new round, not an end', () async {
      await e.addTracks(two());
      e.playlist.repeat = GxRepeat.all;
      await e.next();
      await b.sync();
      fake.finishTrack();
      await Future<void>.delayed(Duration.zero);
      await b.sync();
      expect(port.last['track'], '/a.mp3');
      expect(port.last['completed'], false);
    });
  });

  test('play when already playing does not toggle it off', () async {
    await e.addTracks(two());
    await port.commands.play();
    expect(fake.isPlaying, isTrue);
  });

  group('launch args', () {
    bool all(String _) => true;
    test('keeps audio files, drops flags, other types and missing files', () {
      final r = audioFromArgs([
        '--debug',
        'C:/m/a.MP3',
        'notes.txt',
        '/m/b.flac',
        '/m/b.flac',
        '/x/gone.ogg',
      ], exists: (f) => f != '/x/gone.ogg');
      expect(r, ['C:/m/a.MP3', '/m/b.flac']);
    });
    test('accepts file URIs', () {
      // The conversion is what is measured, not this machine's separator: a
      // Windows build answers with backslashes, which is right there.
      final got = audioFromArgs(['file:///m/My%20Song.mp3'], exists: all);
      expect(got.map((p) => p.replaceAll(r'\', '/')), ['/m/My Song.mp3']);
    });
    test('empty args', () => expect(audioFromArgs([]), isEmpty));
  });

  testWidgets('media keys control playback; session gets published', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final f = FakeBackend();
    final p = FakeSessionPort();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          backend: f,
          persist: false,
          initialTracks: demoTracks(),
          sessionPort: p,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Alpha Trio \u00b7 Amber'));
    await tester.pump();
    expect(p.last['track'], '/demo/amber.flac');
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();
    expect(f.isPlaying, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
    await tester.pump();
    expect(f.opened, '/demo/night_drive.mp3');
    expect(p.last['track'], '/demo/night_drive.mp3');
  });
}
