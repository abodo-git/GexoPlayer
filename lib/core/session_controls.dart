import 'package:audio_service/audio_service.dart';

/// The playback state published to the OS media session, built in one place
/// so it can be asserted without a platform channel.
///
/// [PlaybackState.androidCompactActionIndices] names positions in [controls]
/// that Android draws in the compact notification (up to three). That list is
/// not a fixed length: the session binder reports canPrevious and canNext as
/// false unless the playlist holds more than one track, so a one-track or
/// empty playlist builds a two-item list. A hardcoded [0, 1, 2] then names a
/// control that is not there, so the compact indices are derived from the
/// list that was actually built.
PlaybackState sessionPlaybackState({
  required bool hasTrack,
  required bool playing,
  required Duration position,
  required double speed,
  required bool canNext,
  required bool canPrevious,
  required bool completed,
}) {
  final controls = <MediaControl>[
    if (canPrevious) MediaControl.skipToPrevious,
    playing ? MediaControl.pause : MediaControl.play,
    if (canNext) MediaControl.skipToNext,
    MediaControl.stop,
  ];
  return PlaybackState(
    controls: controls,
    systemActions: const {
      MediaAction.seek,
      MediaAction.seekForward,
      MediaAction.seekBackward,
    },
    androidCompactActionIndices: compactIndicesFor(controls),
    // idle until something is loaded, ready once a track is cued, completed
    // when the queue ran out. [completed] comes from the engine, which knows
    // whether the last track ended or someone pressed stop: a state guessed
    // from the position cannot tell those apart, and offering Play on a queue
    // that is over is the lie that guess produces.
    processingState: hasTrack
        ? (completed
              ? AudioProcessingState.completed
              : AudioProcessingState.ready)
        : AudioProcessingState.idle,
    playing: playing,
    updatePosition: position,
    speed: speed,
  );
}

/// The state a session is left in after Stop.
///
/// Idle is the signal that ends the session: audio_service reads the move to
/// [AudioProcessingState.idle] as the end of the foreground service, and that
/// is what takes the notification off the lock screen. A stopped player that
/// keeps its notification reads as one that will not let go, and the play
/// button on it is attached to a track that is no longer cued. Nothing loaded,
/// nothing playing, no controls.
PlaybackState sessionStoppedState() => PlaybackState(
  controls: const <MediaControl>[],
  systemActions: const <MediaAction>{},
  processingState: AudioProcessingState.idle,
  playing: false,
);

/// Up to three positions in [controls] for Android's compact view, always
/// including the play/pause button that Android draws as the transport
/// control, and never a position past the end of [controls].
List<int> compactIndicesFor(List<MediaControl> controls) {
  final picked = <int>[];
  void pick(bool Function(MediaControl) matches) {
    if (picked.length >= 3) return;
    for (var i = 0; i < controls.length; i++) {
      if (picked.contains(i)) continue;
      if (matches(controls[i])) {
        picked.add(i);
        return;
      }
    }
  }

  pick((c) => c.action == MediaAction.play || c.action == MediaAction.pause);
  pick((c) => c.action == MediaAction.skipToPrevious);
  pick((c) => c.action == MediaAction.skipToNext);
  pick((c) => c.action == MediaAction.stop);
  picked.sort();
  return picked;
}
