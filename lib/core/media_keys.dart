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
}

/// One decision: an intent, plus the amount when the intent needs one.
class MediaKeyCommand {
  const MediaKeyCommand(this.intent, {this.volumeBy = 0});

  final MediaKeyIntent intent;
  final double volumeBy;

  @override
  String toString() =>
      volumeBy == 0 ? '$intent' : '$intent(${volumeBy.toStringAsFixed(2)})';
}

/// How far one volume key press moves the level. The same step the in-app
/// arrow keys use, so the two cannot drift apart.
const mediaKeyVolumeStep = 0.05;

/// Decide what a key means. Pure: no engine, no platform, no clock.
MediaKeyCommand resolveMediaKey(MediaKey key, MediaKeyState s) {
  // Nothing cued: every key is ignored. A player that answers Play with
  // nothing is telling the OS it did something it did not do.
  if (!s.hasTrack) return const MediaKeyCommand(MediaKeyIntent.ignore);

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
      return const MediaKeyCommand(
        MediaKeyIntent.volume,
        volumeBy: mediaKeyVolumeStep,
      );
    case MediaKey.volumeDown:
      return const MediaKeyCommand(
        MediaKeyIntent.volume,
        volumeBy: -mediaKeyVolumeStep,
      );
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
