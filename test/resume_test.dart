import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';
import 'package:gexoplayer/core/track.dart';

void main() {
  test('long tracks resume where they stopped; short ones do not', () async {
    final fake = FakeBackend();
    final e = AudioEngine(onChanged: () {}, backend: fake, checkFiles: false);
    final long = GxTrack('/long.mp3', 'Long');
    final short = GxTrack('/short.mp3', 'Short');
    await e.replaceAndPlay([long, short], 0);
    fake.emitDuration(const Duration(hours: 1));
    fake.emitPosition(const Duration(minutes: 12));
    await Future<void>.delayed(Duration.zero);
    await e.next(); // leave the long track
    expect(e.resume['/long.mp3'], const Duration(minutes: 12).inMilliseconds);

    fake.emitDuration(const Duration(minutes: 3));
    fake.emitPosition(const Duration(minutes: 1));
    await Future<void>.delayed(Duration.zero);
    await e.previous(); // back to the long track
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(e.resume.containsKey('/short.mp3'), isFalse);
    expect(fake.lastSeek, const Duration(minutes: 12));

    // Finishing it clears the bookmark.
    fake.emitDuration(const Duration(hours: 1));
    fake.emitPosition(const Duration(minutes: 59, seconds: 55));
    await Future<void>.delayed(Duration.zero);
    e.noteProgress();
    expect(e.resume.containsKey('/long.mp3'), isFalse);
  });

  test('resume map persists and ignores junk', () {
    final s = GxPlayerState()..resume = {'/a.mp3': 1234};
    expect(GxPlayerState.fromJson(s.toJson()).resume, {'/a.mp3': 1234});
    expect(
      GxPlayerState.fromJson({
        'resume': {'/b': 'x', '/c': -1, 5: 3},
      }).resume,
      isEmpty,
    );
  });
}
