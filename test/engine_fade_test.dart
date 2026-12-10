import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  late FakeBackend fake;
  late AudioEngine e;

  setUp(() {
    fake = FakeBackend();
    e = AudioEngine(backend: fake, onChanged: () {}, checkFiles: false);
  });

  List<GxTrack> two() => [GxTrack('/a.mp3', 'A'), GxTrack('/b.mp3', 'B')];

  test('off by default: a position tick writes no volume at all', () async {
    await e.addTracks(two());
    fake.emitDuration(const Duration(seconds: 200));
    final before = fake.volumeWrites;
    for (var i = 0; i <= 200; i++) {
      fake.emitPosition(Duration(seconds: i));
    }
    await Future<void>.delayed(Duration.zero);
    expect(e.trackFade, Duration.zero);
    expect(fake.volumeWrites, before);
  });

  test(
    'the level follows the envelope, in a bounded number of writes',
    () async {
      await e.setTrackFade(const Duration(seconds: 4));
      await e.addTracks(two());
      fake.emitDuration(const Duration(seconds: 200));
      final start = fake.volumeWrites;

      fake.emitPosition(const Duration(seconds: 1));
      await Future<void>.delayed(Duration.zero);
      // A quarter of 0.8 volume, which is 20 of mpv's 0..100.
      expect(fake.volume, closeTo(20, 1));

      // The level is written per envelope step, not per position tick.
      // Walking the same four seconds at four times the tick rate must not
      // multiply the writes: that is the difference between a fade and a
      // storm of volume sets.
      for (var t = 0; t <= 4000; t += 20) {
        fake.emitPosition(Duration(milliseconds: t));
      }
      await Future<void>.delayed(Duration.zero);
      final coarse = fake.volumeWrites - start;

      await e.setTrackFade(Duration.zero);
      await e.setTrackFade(const Duration(seconds: 4));
      fake.emitPosition(const Duration(seconds: 100));
      await Future<void>.delayed(Duration.zero);
      final fineStart = fake.volumeWrites;
      for (var t = 0; t <= 4000; t += 5) {
        fake.emitPosition(Duration(milliseconds: t));
      }
      await Future<void>.delayed(Duration.zero);
      final fine = fake.volumeWrites - fineStart;

      expect(coarse, lessThanOrEqualTo(70));
      expect(fine, lessThanOrEqualTo(70));
      expect(
        (fine - coarse).abs(),
        lessThanOrEqualTo(2),
        reason: 'writes followed the ticks, not the envelope',
      );

      fake.emitPosition(const Duration(seconds: 100));
      await Future<void>.delayed(Duration.zero);
      expect(fake.volume, closeTo(80, 1));

      fake.emitPosition(const Duration(seconds: 198));
      await Future<void>.delayed(Duration.zero);
      expect(fake.volume, closeTo(40, 1));
    },
  );

  test('turning the fade off restores full volume', () async {
    await e.setTrackFade(const Duration(seconds: 4));
    await e.addTracks(two());
    fake.emitDuration(const Duration(seconds: 200));
    fake.emitPosition(const Duration(seconds: 1));
    await Future<void>.delayed(Duration.zero);
    expect(fake.volume, closeTo(20, 1));
    await e.setTrackFade(Duration.zero);
    expect(fake.volume, closeTo(80, 1));
  });

  test(
    'the boundary costs nothing: the same stream calls with the fade on',
    () async {
      // The claim this test exists for: a fade must not buy its smoothness with
      // silence. The next file is still opened in the completion callback, with
      // no stop and no seek between the two, whether the fade is on or off.
      Future<List<String>> boundary({required bool fade}) async {
        final f = FakeBackend();
        final en = AudioEngine(backend: f, onChanged: () {}, checkFiles: false);
        if (fade) await en.setTrackFade(const Duration(seconds: 3));
        await en.addTracks([GxTrack('/a.mp3', 'A'), GxTrack('/b.mp3', 'B')]);
        f.emitDuration(const Duration(seconds: 200));
        f.emitPosition(const Duration(seconds: 199));
        await Future<void>.delayed(Duration.zero);

        final sync = Stopwatch()..start();
        f.finishTrack();
        final syncUs = sync.elapsedMicroseconds;
        sync.stop();
        final whole = Stopwatch()..start();
        while (!f.openLog.contains('/b.mp3') &&
            whole.elapsedMilliseconds < 500) {
          await Future<void>.delayed(Duration.zero);
        }
        whole.stop();
        // ignore: avoid_print
        print(
          'BOUNDARY fade=$fade sync=${syncUs}us '
          'to-open=${whole.elapsedMicroseconds}us opens=${f.openLog.length} '
          'seeks=${f.seeks.length} stops=${f.stops}',
        );
        return [
          ...f.openLog.map((p) => 'open $p'),
          ...f.seeks.map((d) => 'seek ${d.inMilliseconds}'),
          'stops ${f.stops}',
        ];
      }

      final withFade = await boundary(fade: true);
      final without = await boundary(fade: false);
      expect(withFade, without);
    },
  );
}
