import 'audio_engine.dart';

/// A media key, as a value, so what it means can be decided and asserted
/// without a platform channel.
enum MediaKey {
  play,
  pause,
  playPause,
  stop,
  next,
  previous,
  mute,
  volumeUp,
  volumeDown,
}

/// What the player should do about a key. Separate from [MediaKey] because the
/// same key means different things depending on the player's state: Play on a
/// finished queue restarts it, Play while playing is not a pause, and Stop on a
/// paused player still clears the position.
enum MediaKeyIntent {
  play,
  pause,
  toggle,
  restart,
  stop,
  next,
  previous,
  mute,
  volume,
  ignore,
}

/// The player as a media key sees it. Only the facts a key can depend on, so a
/// test can state a situation in one line.
class MediaKeyState {
  const MediaKeyState({
    this.hasTrack = false,
    this.playing = false,
    this.completed = false,
    this.canNext = false,
    this.canPrevious = false,
    this.volume = 1,
    this.muted = false,
  });

  /// Something is cued. False means the player has nothing to act on, and
  /// every key is a no-op rather than a command that reports success.
  final bool hasTrack;
  final bool playing;

  /// The queue ran out on its own, from the engine's `ended`. Distinct from
  /// paused: a paused track resumes where it is, a finished one has nowhere to
  /// resume to.
  final bool completed;

  final bool canNext;
  final bool canPrevious;

  /// The player's level, 0..1, and whether it is muted. Volume and mute are
  /// player state rather than track state, which is why they are answered even
  /// when nothing is cued.
  final double volume;
  final bool muted;
}

/// One decision: an intent, plus the amount when the intent needs one.
class MediaKeyCommand {
  const MediaKeyCommand(this.intent, {this.volumeBy = 0, this.unmute = false});

  final MediaKeyIntent intent;
  final double volumeBy;

  /// Volume up while muted is the user asking to hear it again, so the command
  /// says so rather than leaving the unmute to a side effect of setting a
  /// level above zero.
  final bool unmute;

  @override
  String toString() => [
    '$intent',
    if (volumeBy != 0) volumeBy.toStringAsFixed(2),
    if (unmute) 'unmute',
  ].join(' ');
}

/// What a volume key does, including the ends of the range.
///
/// At the ceiling volume up does nothing: a command that cannot move the level
/// would still be reported to the OS as a change. At the floor volume down does
/// nothing for the same reason. While muted, volume up unmutes and raises -
/// otherwise the key appears to work while staying silent - and volume down
/// lowers the level that is waiting behind the mute.
MediaKeyCommand _volumeKey(bool up, MediaKeyState s) {
  if (up) {
    if (s.muted) {
      return const MediaKeyCommand(
        MediaKeyIntent.volume,
        volumeBy: mediaKeyVolumeStep,
        unmute: true,
      );
    }
    if (s.volume >= 1) return const MediaKeyCommand(MediaKeyIntent.ignore);
    return const MediaKeyCommand(
      MediaKeyIntent.volume,
      volumeBy: mediaKeyVolumeStep,
    );
  }
  if (s.volume <= 0) return const MediaKeyCommand(MediaKeyIntent.ignore);
  return const MediaKeyCommand(
    MediaKeyIntent.volume,
    volumeBy: -mediaKeyVolumeStep,
  );
}

/// How far one volume key press moves the level. The same step the in-app
/// arrow keys use, so the two cannot drift apart.
const mediaKeyVolumeStep = 0.05;

/// Decide what a key means. Pure: no engine, no platform, no clock.
MediaKeyCommand resolveMediaKey(MediaKey key, MediaKeyState s) {
  // Nothing cued: transport keys are ignored. A player that answers Play with
  // nothing is telling the OS it did something it did not do. Volume and mute
  // are not transport: they are the player's own level, so they are answered
  // whether or not a track is cued - a hardware key that works only sometimes
  // is worse than one that never does.
  if (!s.hasTrack) {
    switch (key) {
      case MediaKey.mute:
        return const MediaKeyCommand(MediaKeyIntent.mute);
      case MediaKey.volumeUp:
        return _volumeKey(true, s);
      case MediaKey.volumeDown:
        return _volumeKey(false, s);
      default:
        return const MediaKeyCommand(MediaKeyIntent.ignore);
    }
  }

  switch (key) {
    case MediaKey.play:
      if (s.playing) return const MediaKeyCommand(MediaKeyIntent.ignore);
      return MediaKeyCommand(
        s.completed ? MediaKeyIntent.restart : MediaKeyIntent.play,
      );
    case MediaKey.pause:
      return MediaKeyCommand(
        s.playing ? MediaKeyIntent.pause : MediaKeyIntent.ignore,
      );
    case MediaKey.playPause:
      if (s.playing) return const MediaKeyCommand(MediaKeyIntent.pause);
      return MediaKeyCommand(
        s.completed ? MediaKeyIntent.restart : MediaKeyIntent.toggle,
      );
    case MediaKey.stop:
      // Allowed while paused: the key means "let go of this track", not
      // "stop the sound".
      return const MediaKeyCommand(MediaKeyIntent.stop);
    case MediaKey.next:
      return MediaKeyCommand(
        s.canNext ? MediaKeyIntent.next : MediaKeyIntent.ignore,
      );
    case MediaKey.previous:
      return MediaKeyCommand(
        s.canPrevious ? MediaKeyIntent.previous : MediaKeyIntent.ignore,
      );
    case MediaKey.mute:
      return const MediaKeyCommand(MediaKeyIntent.mute);
    case MediaKey.volumeUp:
      return _volumeKey(true, s);
    case MediaKey.volumeDown:
      return _volumeKey(false, s);
  }
}

/// Applies a resolved key to the engine. The only place a media key touches
/// playback, so the decision table above is the whole rule set.
class GxMediaKeyRouter {
  GxMediaKeyRouter(this.engine);

  final AudioEngine engine;

  MediaKeyState get state {
    final pl = engine.playlist;
    final many = pl.tracks.length > 1;
    return MediaKeyState(
      hasTrack: pl.current != null,
      playing: engine.playing,
      completed: engine.ended,
      canNext: many,
      canPrevious: many,
      volume: engine.volume,
      muted: engine.muted,
    );
  }

  Future<void> handle(MediaKey key) async {
    final cmd = resolveMediaKey(key, state);
    switch (cmd.intent) {
      case MediaKeyIntent.play:
        if (!engine.playing) await engine.toggle();
      case MediaKeyIntent.pause:
        if (engine.playing) await engine.toggle();
      case MediaKeyIntent.toggle:
        await engine.toggle();
      case MediaKeyIntent.restart:
        // A finished queue resumes at its end, so playing it again has to
        // start at zero or it ends again on the first tick.
        await engine.seek(Duration.zero);
        if (!engine.playing) await engine.toggle();
      case MediaKeyIntent.stop:
        if (engine.playing) await engine.toggle();
        await engine.seek(Duration.zero);
      case MediaKeyIntent.next:
        await engine.next();
      case MediaKeyIntent.previous:
        await engine.previous();
      case MediaKeyIntent.mute:
        await engine.toggleMute();
      case MediaKeyIntent.volume:
        if (cmd.unmute && engine.muted) await engine.toggleMute();
        await engine.setVolume(engine.volume + cmd.volumeBy);
      case MediaKeyIntent.ignore:
        break;
    }
  }
}

/// The platform half: an adapter turns what an OS delivers into [MediaKey]s and
/// pushes them here. Nothing in this file talks to an OS, and no OS delivery
/// has been verified: Windows media keys over SMTC need a device pass.
abstract class MediaKeySource {
  Stream<MediaKey> get keys;
  Future<void> dispose();
}

/// A source that never delivers anything. What the app is wired to today, on
/// purpose: the rules and the router are proven, the OS half is not, and a
/// player that claims keys it does not receive is the same lie as a control
/// that does nothing.
class SilentMediaKeys implements MediaKeySource {
  const SilentMediaKeys();

  @override
  Stream<MediaKey> get keys => const Stream<MediaKey>.empty();

  @override
  Future<void> dispose() async {}
}
