import 'dart:async';

/// What the phone says about the sound it is allowed to make.
enum GxAudioEvent {
  /// A call, an alarm, another app taking the audio: stop while it lasts.
  interruptionBegan,

  /// The interruption is over and the sound may come back.
  interruptionEnded,

  /// The headphones came out. Playing on would put the music in the room.
  headphonesOut,
}

/// Where those events come from.
///
/// Implemented with audio_session on a phone and by a fake in tests, so the
/// rules below can be checked without hardware: the one thing a test cannot do
/// is pull the headphones out.
abstract class AudioFocusSource {
  Stream<GxAudioEvent> get events;
  Future<void> dispose();
}

/// What to do about them.
///
/// Two rules, and the difference between them is the whole point: an
/// interruption is temporary and gives the sound back when it ends, and
/// headphones coming out never do. A pause the user asked for is never undone
/// here either - the player only resumes what the phone paused
/// (test/audio_focus_test.dart).
class GxAudioFocus {
  final AudioFocusSource source;
  final bool Function() isPlaying;
  final Future<void> Function() pause;
  final Future<void> Function() resume;

  StreamSubscription<GxAudioEvent>? _sub;
  bool _pausedByPhone = false;

  GxAudioFocus({
    required this.source,
    required this.isPlaying,
    required this.pause,
    required this.resume,
  });

  /// True while the current pause is one this class made, which is the only
  /// kind it is allowed to undo.
  bool get pausedByPhone => _pausedByPhone;

  void attach() {
    _sub = source.events.listen(handle);
  }

  /// One event at a time, so the rules can be read and tested in order.
  Future<void> handle(GxAudioEvent event) async {
    switch (event) {
      case GxAudioEvent.interruptionBegan:
        if (!isPlaying()) return; // already quiet: nothing to stop
        _pausedByPhone = true;
        await pause();
      case GxAudioEvent.interruptionEnded:
        // Resume only a pause this class made, and only if the sound is still
        // stopped: resume goes through the same toggle as pause, so calling it
        // on a player that is already playing would stop it.
        if (!_pausedByPhone || isPlaying()) {
          _pausedByPhone = false;
          return;
        }
        _pausedByPhone = false;
        await resume();
      case GxAudioEvent.headphonesOut:
        // The pause is real either way, but it is not ours to undo: the next
        // thing that would have played is the speaker in a quiet room.
        _pausedByPhone = false;
        if (!isPlaying()) return;
        await pause();
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await source.dispose();
  }
}
