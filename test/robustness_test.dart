import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/playlist.dart';
import 'package:gexoplayer/core/track.dart';

List<GxTrack> mk(int n) => [
  for (var i = 0; i < n; i++) GxTrack('/t$i.mp3', 't$i'),
];

void main() {
  group('shuffle', () {
    test('visits every track once, then stops when repeat is off', () {
      final pl = GxPlaylist(rng: Random(1))..shuffle = true;
      pl.add(mk(6));
      final seen = <String>{pl.current!.path};
      for (var i = 0; i < 5; i++) {
        final t = pl.next(auto: true);
        expect(t, isNotNull);
        expect(seen.add(t!.path), isTrue, reason: 'no repeats in a round');
      }
      expect(pl.next(auto: true), isNull);
    });

    test('repeat all starts a new round and avoids an immediate repeat', () {
      final pl = GxPlaylist(rng: Random(2))
        ..shuffle = true
        ..repeat = GxRepeat.all;
      pl.add(mk(4));
      var prev = pl.current;
      for (var i = 0; i < 40; i++) {
        final t = pl.next(auto: true);
        expect(t, isNotNull);
        expect(t, isNot(same(prev)));
        prev = t;
      }
    });

    test('manual next after a finished round keeps going', () {
      final pl = GxPlaylist(rng: Random(3))..shuffle = true;
      pl.add(mk(3));
      for (var i = 0; i < 10; i++) {
        expect(pl.next(), isNotNull);
      }
    });

    test('removing a track mid-round is safe', () {
      final pl = GxPlaylist(rng: Random(4))..shuffle = true;
      pl.add(mk(5));
      pl.next();
      pl.removeAt(0);
      pl.removeAt(99); // out of range is ignored
      pl.removeAt(-1);
      for (var i = 0; i < 6; i++) {
        pl.next();
      }
      expect(pl.tracks.length, 4);
    });
  });

  group('engine remove / clear', () {
    late FakeBackend fake;
    late AudioEngine e;
    setUp(() {
      fake = FakeBackend();
      e = AudioEngine(onChanged: () {}, backend: fake, checkFiles: false);
    });

    test('removing the playing track plays the one that replaces it', () async {
      await e.replaceAndPlay(mk(3), 1);
      expect(fake.opened, '/t1.mp3');
      await e.removeTrack(1);
      expect(e.playlist.current!.path, '/t2.mp3');
      expect(fake.opened, '/t2.mp3');
      expect(e.playing, isTrue);
    });

    test('removing the playing last track wraps to the new last one', () async {
      await e.replaceAndPlay(mk(3), 2);
      await e.removeTrack(2);
      expect(e.playlist.current!.path, '/t1.mp3');
      expect(fake.opened, '/t1.mp3');
    });

    test('removing the only track stops playback', () async {
      await e.replaceAndPlay(mk(1), 0);
      await e.removeTrack(0);
      expect(e.playlist.current, isNull);
      expect(e.playing, isFalse);
    });

    test('removing a different track leaves playback alone', () async {
      await e.replaceAndPlay(mk(3), 1);
      final before = List<String>.of(fake.openLog);
      await e.removeTrack(0);
      expect(e.playlist.current!.path, '/t1.mp3');
      expect(fake.openLog, before);
      expect(e.playing, isTrue);
    });

    test(
      'removing the current track while paused cues without playing',
      () async {
        await e.replaceAndPlay(mk(3), 0);
        await e.toggle(); // pause
        await e.removeTrack(0);
        expect(fake.opened, '/t1.mp3');
        expect(e.playing, isFalse);
      },
    );

    test('clear stops playback; bad indexes are ignored', () async {
      await e.replaceAndPlay(mk(3), 0);
      await e.removeTrack(42);
      expect(e.playlist.tracks.length, 3);
      await e.clearPlaylist();
      expect(e.playlist.tracks, isEmpty);
      expect(e.playing, isFalse);
    });

    test('rapid next/previous never leaves the index out of range', () async {
      await e.replaceAndPlay(mk(4), 0);
      for (var i = 0; i < 50; i++) {
        await (i.isEven ? e.next() : e.previous());
        expect(e.playlist.index, inInclusiveRange(0, 3));
      }
    });
  });
}
