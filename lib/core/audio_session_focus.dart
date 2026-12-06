import 'dart:async';

import 'package:audio_session/audio_session.dart';

import 'audio_focus.dart';

/// The phone's own events, read from audio_session.
///
/// This is the only file that knows audio_session exists: everything about what
/// to do with the events lives in [GxAudioFocus], which takes a stream instead
/// of a plugin so it can be tested.
class AudioSessionFocus implements AudioFocusSource {
  final StreamController<GxAudioEvent> _ctl =
      StreamController<GxAudioEvent>.broadcast();
  final List<StreamSubscription<Object?>> _subs = [];

  @override
  Stream<GxAudioEvent> get events => _ctl.stream;

  /// Ask the phone for a music session, then listen to what it says about it.
  static Future<AudioSessionFocus> start() async {
    final self = AudioSessionFocus();
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    self._subs.add(
      session.interruptionEventStream.listen((e) {
        if (e.begin) {
          // Ducking is a volume change, not a stop: the player has no ducking
          // to do, so the only begin worth acting on is the one that asks for
          // silence.
          if (e.type == AudioInterruptionType.duck) return;
          self._ctl.add(GxAudioEvent.interruptionBegan);
          return;
        }
        self._ctl.add(GxAudioEvent.interruptionEnded);
      }),
    );
    self._subs.add(
      session.becomingNoisyEventStream.listen(
        (_) => self._ctl.add(GxAudioEvent.headphonesOut),
      ),
    );
    return self;
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _ctl.close();
  }
}
