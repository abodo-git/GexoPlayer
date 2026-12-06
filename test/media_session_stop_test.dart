import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_service_port.dart';
import 'package:gexoplayer/core/media_session.dart';
import 'package:gexoplayer/core/session_controls.dart';

/// Stop, as the OS sends it.
///
/// Pressing Stop in the notification or on the lock screen has two halves: the
/// engine stops, and the session is emptied so the notification goes away. Only
/// the first half used to happen, and the notification outlived the playback
/// with a track at 0:00 on it. This is the half that cannot be seen without a
/// phone, pinned where it can be.

void main() {
  test('stop stops the engine, then empties the session', () async {
    final order = <String>[];
    final c = GxSessionCommands();
    c.stop = () async => order.add('engine');
    final handler = GxAudioHandler(c);

    final states = <PlaybackState>[];
    final items = <MediaItem?>[];
    handler.playbackState.listen(states.add);
    handler.mediaItem.listen(items.add);

    await handler.stop();
    await Future<void>.delayed(Duration.zero);

    expect(order, ['engine'], reason: 'the engine is stopped first');
    expect(states.last.processingState, AudioProcessingState.idle);
    expect(states.last.playing, isFalse);
    expect(states.last.controls, isEmpty, reason: 'no button on nothing');
    expect(items.last, isNull, reason: 'the track is off the session');
  });

  test('a session left idle is what the OS reads as the end', () {
    final s = sessionStoppedState();
    expect(s.processingState, AudioProcessingState.idle);
    expect(s.playing, isFalse);
    expect(s.controls, isEmpty);
    expect(s.androidCompactActionIndices, isNull);
  });

  test('the other commands still go straight to the engine', () async {
    final order = <String>[];
    final c = GxSessionCommands();
    c.play = () async => order.add('play');
    c.pause = () async => order.add('pause');
    c.next = () async => order.add('next');
    c.previous = () async => order.add('previous');
    c.seek = (d) async => order.add('seek ${d.inSeconds}');
    final handler = GxAudioHandler(c);

    await handler.play();
    await handler.pause();
    await handler.skipToNext();
    await handler.skipToPrevious();
    await handler.seek(const Duration(seconds: 42));

    expect(order, ['play', 'pause', 'next', 'previous', 'seek 42']);
  });
}
