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
    // idle until something is loaded, ready once a track is cued. There is no
    // completed state here on purpose: publish() carries no completion signal
    // and the engine auto-advances when a track ends, so reaching "ended"
    // needs a new field on the port rather than a guess made from position.
    processingState: hasTrack
        ? AudioProcessingState.ready
        : AudioProcessingState.idle,
    playing: playing,
    updatePosition: position,
    speed: speed,
  );
}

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
