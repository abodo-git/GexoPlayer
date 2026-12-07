import 'dart:async';

import 'dart:io';

import 'app_log.dart';
import 'backend.dart';
import 'equalizer.dart';
import 'metadata.dart';
import 'playlist.dart';
import 'replay_gain.dart';
import 'sleep_timer.dart';
import 'state.dart';
import 'track.dart';

/// Owns the audio backend and the playlist. UI listens via [onChanged]
/// and the position/duration streams.
class AudioEngine {
  final AudioBackend backend;
  final GxPlaylist playlist = GxPlaylist();
  final GxEq eq = GxEq();
  final void Function() onChanged;

  /// Check that files exist before playing (off for demo/test paths).
  final bool checkFiles;

  /// Called when a track actually starts (history, scrobbling).
  void Function(GxTrack)? onTrackStarted;

  /// Called when a track's length is read from its file, so the library index
  /// can learn it: the index is what every list and total outside the player
  /// reads, and until now only a scan ever wrote to it.
  void Function(GxTrack)? onDurationLearned;
  late final GxSleepTimer sleep;

  double _volume = 0.8;

  /// The sleep timer's fade, 1.0 when nothing is fading. Kept apart from
  /// [_volume] on purpose: the user's volume is theirs and a fade is not
  /// allowed to change it, or a cancelled timer leaves the player damped.
  double _fade = 1.0;
  double get volume => _volume;
  bool _muted = false;
  bool get muted => _muted;
  double _speed = 1.0;
  double get speed => _speed;

  GxReplayGain _rg = GxReplayGain.off;
  GxReplayGain get replayGain => _rg;
  Duration? loopA, loopB;
  bool get looping => loopA != null && loopB != null;

  /// Resume points for long tracks (podcasts, mixes, audiobooks).
  static const resumeMinLength = Duration(minutes: 20);
  final Map<String, int> resume = {};
  Duration _lastPos = Duration.zero, _lastDur = Duration.zero;
  String? _playingPath;

  /// Remember where the current track is, if it is long enough to matter;
  /// forget it once it is nearly finished.
  void noteProgress() {
    final path = _playingPath;
    if (path == null || _lastDur < resumeMinLength) return;
    if (_lastPos > const Duration(seconds: 10) &&
        _lastPos < _lastDur - const Duration(seconds: 15)) {
      resume[path] = _lastPos.inMilliseconds;
    } else {
      resume.remove(path);
    }
  }

  AudioEngine({
    required this.onChanged,
    AudioBackend? backend,
    this.checkFiles = true,
  }) : backend = backend ?? MediaKitBackend() {
    unawaited(this.backend.setOption('gapless-audio', 'yes'));
    unawaited(this.backend.setOption('prefetch-playlist', 'yes'));
    this.backend.errors.listen((m) => unawaited(_onPlayError(m)));
    this.backend.completed.listen((done) {
      if (done) _play(playlist.next(auto: true));
    });
    this.backend.playingStream.listen((_) => onChanged());
    this.backend.position.listen((p) => _lastPos = p);
    this.backend.duration.listen((d) {
      final firstLength = _lastDur == Duration.zero && d > Duration.zero;
      _lastDur = d;
      // The length arriving is the first evidence that the file has actually
      // been parsed, and mpv's tags are only worth reading from then on. The
      // read at the start of playback can come back empty because open()
      // returns when the loadfile command is accepted, not when the tags are
      // there - and an empty read is indistinguishable from a file with no
      // ReplayGain, so the gain silently stayed at unity. Re-read here, once,
      // when the length says the file is real.
      if (firstLength && _rg != GxReplayGain.off) {
        final t = playlist.current;
        if (t != null) unawaited(_readReplayGain(t));
      }
    });
    sleep = GxSleepTimer(
      // The last five seconds come down rather than stop: the timer exists to
      // end the music while someone is falling asleep, and a cut at full volume
      // is the thing that ends that instead.
      fade: const Duration(seconds: 5),
      onFade: (f) {
        _fade = f;
        unawaited(_applyVolume());
        onChanged();
      },
      onFire: () async {
        if (this.backend.isPlaying) await this.backend.playOrPause();
        onChanged();
      },
      onTick: onChanged,
    );
  }

  Stream<Duration> get position => backend.position;
  Stream<Duration> get duration => backend.duration;
  bool get playing => backend.isPlaying;

  /// Apply a saved [GxPlayerState] and cue the current track at [resumeAt]
  /// without autoplaying.
  ///
  /// [resolve] turns a saved path into a track. The saved state holds paths
  /// only - no tags, no lengths - so the caller decides how much a restored
  /// track knows: the library index knows each scanned file's duration, and a
  /// queue rebuilt from bare paths knows nothing about any of them.
  Future<void> restore(
    GxPlayerState s, {
    Duration resumeAt = Duration.zero,
    GxTrack Function(String path)? resolve,
  }) async {
    eq.copyFrom(s.eq);
    resume
      ..clear()
      ..addAll(s.resume);
    _volume = s.volume;
    _speed = s.speed;
    _rg = s.replayGain;
    _meter = s.meter;
    if (_meter) await backend.setLevelMeter(true);
    final make = resolve ?? GxTrack.fromPath;
    playlist.tracks
      ..clear()
      ..addAll(s.tracks.map(make));
    playlist.index = s.index;
    playlist.shuffle = s.shuffle;
    playlist.repeat = s.repeat;
    final current = playlist.current;
    if (current != null) {
      _playingPath = current.path;
      try {
        await backend.open(current.path, play: false);
        unawaited(_loadMeta(current));
        if (resumeAt > Duration.zero) {
          unawaited(
            Future.delayed(const Duration(milliseconds: 400), () {
              backend.seek(resumeAt);
            }),
          );
        }
      } catch (_) {}
    }
    unawaited(loadAllMetadata());
    await backend.setSpeed(_speed);
    await applyEq();
    onChanged();
  }

  /// Replace the playlist with [tracks] and start playing at [start].
  Future<void> replaceAndPlay(List<GxTrack> tracks, int start) async {
    playlist.clear();
    playlist.add(tracks);
    if (tracks.isEmpty) {
      await _play(null);
      onChanged();
      return;
    }
    playlist.select(start.clamp(0, tracks.length - 1));
    await _play(playlist.current);
    unawaited(loadAllMetadata());
    onChanged();
  }

  Future<void> addTracks(Iterable<GxTrack> t) async {
    final list = t.toList();
    final first = playlist.tracks.isEmpty;
    playlist.add(list);
    if (first) await _play(playlist.current);
    unawaited(loadAllMetadata());
    onChanged();
  }

  /// Append [t] and mark it to play right after the current track.
  ///
  /// This is the library's "Play next": the tracks go on the playlist so the
  /// list keeps them, and onto the play-next queue so the engine jumps to
  /// them before continuing in order. On an empty player they simply start.
  Future<void> addNext(Iterable<GxTrack> t) async {
    final list = t.toList();
    if (list.isEmpty) return;
    final wasEmpty = playlist.tracks.isEmpty;
    playlist.add(list);
    if (!wasEmpty) {
      for (final x in list) {
        playlist.queue.remove(x);
        playlist.queue.add(x);
      }
    }
    if (wasEmpty) await _play(playlist.current);
    unawaited(loadAllMetadata());
    onChanged();
  }

  Future<void> _loadMeta(GxTrack t) async {
    final had = t.duration;
    await GxMetadata.load(t);
    if (had == null && t.duration != null) onDurationLearned?.call(t);
    onChanged();
  }

  /// Read tags for every track that has none yet, current track first.
  Future<void> loadAllMetadata() async {
    final cur = playlist.current;
    if (cur != null) await GxMetadata.load(cur);
    onChanged();
    var n = 0;
    for (final t in List<GxTrack>.of(playlist.tracks)) {
      if (t.metaLoaded) continue;
      final had = t.duration;
      await GxMetadata.load(t, cover: false);
      if (had == null && t.duration != null) onDurationLearned?.call(t);
      if (++n % 10 == 0) onChanged();
    }
    onChanged();
  }

  int _skipStreak = 0;

  Future<void> _play(GxTrack? t, {bool forward = true}) async {
    clearLoop();
    if (t == null) {
      await backend.stop();
      onChanged();
      return;
    }
    if (checkFiles && !File(t.path).existsSync()) {
      t.missing = true;
      await _skip(forward);
      return;
    }
    _skipStreak = 0;
    t.missing = false;
    playbackError = null;
    noteProgress(); // leaving the previous track
    _lastPos = Duration.zero;
    _lastDur = Duration.zero;
    _playingPath = t.path;
    await backend.open(t.path);
    await _readReplayGain(t);
    final at = resume[t.path];
    if (at != null) {
      unawaited(
        Future.delayed(
          const Duration(milliseconds: 400),
          () => backend.seek(Duration(milliseconds: at)),
        ),
      );
    }
    onTrackStarted?.call(t);
    if (!t.metaLoaded) unawaited(_loadMeta(t));
    if (t.metaLoaded && t.cover == null) unawaited(_reloadCover(t));
    onChanged();
  }

  /// A file is missing or failed to play: mark it and move on, but stop
  /// when every track in the list has failed in a row.
  Future<void> _skip(bool forward) async {
    onChanged();
    if (++_skipStreak >= playlist.tracks.length) {
      _skipStreak = 0;
      await backend.stop();
      return;
    }
    await _play(
      forward ? playlist.next(auto: true) : playlist.previous(),
      forward: forward,
    );
  }

  /// A playback failure, from the backend's error stream.
  ///
  /// Two different things arrive here and they must not be dressed the same
  /// way. A file that is not there is a claim about his library, and the red
  /// strike is the styling that says so. A file that is there but will not
  /// play is a failure of playback, and it stops rather than skipping: walking
  /// the queue on one error marks every track in the list as broken, which
  /// from the outside looks like the library was lost.
  Future<void> _onPlayError(String message) async {
    final t = playlist.current;
    if (t == null) return;
    unawaited(GxAppLog.write('PLAYBACK error on ${t.path}: $message'));
    if (!File(t.path).existsSync()) {
      t.missing = true;
      await _skip(true);
      return;
    }
    playbackError = message.trim().isEmpty ? 'Playback failed' : message;
    await backend.stop();
    onChanged();
  }

  /// The last playback failure, for the interface to say out loud. Cleared
  /// when a track opens. Never written to disk: a failure to play is not a
  /// property of the library.
  String? playbackError;

  bool _meter = false;
  bool get meter => _meter;
  /// Turn the meter on if the engine can honour it, and refuse out loud if it
  /// cannot. A setting that can stop the player from playing has to fail
  /// loudly and leave playback alone.
  Future<bool> setMeter(bool on) async {
    final was = _meter;
    _meter = on;
    final ok = await backend.setLevelMeter(on);
    if (!ok) {
      _meter = was;
      unawaited(GxAppLog.write(
        'level meter refused: this audio engine has no filter to measure with',
      ));
    }
    onChanged();
    return ok;
  }

  Future<double?> level() => backend.level();

  Future<void> setReplayGain(GxReplayGain m) async {
    _rg = m;
    // Nothing is written to the player as a property any more: the gain is
    // arithmetic on the volume, so the track that is playing can be levelled
    // where it stands without a reload, a filter, or an error about either.
    final t = playlist.current;
    if (t != null) await _readReplayGain(t);
    onChanged();
  }

  /// A-B loop: first call sets A at [pos], second sets B, third clears.
  Future<void> cycleLoop(Duration pos) async {
    if (loopA == null) {
      loopA = pos;
    } else if (loopB == null) {
      if (pos <= loopA!) return;
      loopB = pos;
      await backend.setAbLoop(loopA, loopB);
    } else {
      clearLoop();
    }
    onChanged();
  }

  void clearLoop() {
    if (loopA == null && loopB == null) return;
    loopA = loopB = null;
    unawaited(backend.setAbLoop(null, null));
  }

  // Tracks scanned in bulk skip cover art; fetch it when they start playing.
  Future<void> _reloadCover(GxTrack t) async {
    final tags = GxMetadata.readSync(t.path);
    t.cover = tags.cover;
    onChanged();
  }

  /// Remove a track. Removing the one that is playing moves on to the
  /// track that took its place (keeping play/pause state), or stops when
  /// the list is now empty.
  Future<void> removeTrack(int i) async {
    final pl = playlist;
    if (i < 0 || i >= pl.tracks.length) return;
    final wasCurrent = pl.index == i;
    final wasPlaying = playing;
    pl.removeAt(i);
    if (wasCurrent) {
      final next = pl.current;
      if (next == null) {
        clearLoop();
        await backend.stop();
        _playingPath = null;
      } else if (wasPlaying) {
        await _play(next);
      } else {
        clearLoop();
        _playingPath = next.path;
        await backend.open(next.path, play: false);
      }
    }
    onChanged();
  }

  /// Remove several tracks at once, given their indices before any removal.
  /// If the playing track goes, playback moves to the track that takes its
  /// place (keeping play/pause state), or stops when nothing is left.
  Future<void> removeTracks(Iterable<int> idxs) async {
    final pl = playlist;
    final set = idxs.where((i) => i >= 0 && i < pl.tracks.length).toSet();
    if (set.isEmpty) return;
    final curIdx = pl.index;
    final wasPlaying = playing;
    final removedCurrent = curIdx != null && set.contains(curIdx);
    final ordered = set.toList()..sort((a, b) => b.compareTo(a));
    for (final i in ordered) {
      pl.removeAt(i);
    }
    if (removedCurrent) {
      final next = pl.current;
      if (next == null) {
        clearLoop();
        _playingPath = null;
        await backend.stop();
      } else if (wasPlaying) {
        await _play(next);
      } else {
        clearLoop();
        _playingPath = next.path;
        await backend.open(next.path, play: false);
      }
    }
    onChanged();
  }

  /// Empty the playlist and stop playback.
  Future<void> clearPlaylist() async {
    playlist.clear();
    clearLoop();
    _playingPath = null;
    await backend.stop();
    onChanged();
  }

  Future<void> playIndex(int i) async {
    playlist.select(i);
    await _play(playlist.current);
  }

  Future<void> next() => _play(playlist.next());
  Future<void> previous() => _play(playlist.previous(), forward: false);
  Future<void> toggle() => backend.playOrPause();
  Future<void> seek(Duration d) => backend.seek(d);

  Future<void> setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0).toDouble();
    if (_muted && _volume > 0) _muted = false;
    await _applyVolume();
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    await _applyVolume();
    onChanged();
  }

  Future<void> setSpeed(double s) async {
    _speed = s.clamp(0.5, 2.0).toDouble();
    await backend.setSpeed(_speed);
    onChanged();
  }

  Future<void> _applyVolume() async {
    final out = _muted
        ? 0.0
        : (_volume * 100 * _fade * eq.preampGain * _rgFactor)
              .clamp(0.0, 130.0)
              .toDouble();
    await backend.setVolume(out);
  }

  /// The ReplayGain multiplier in force: 1.0 when it is off or the file has no
  /// tags.
  ///
  /// mpv's own `replaygain` property builds an audio filter, and the libmpv we
  /// ship has none: his log shows "Audio filter initialized failed!" and the
  /// track never starts. The gain is a number in the tags and applying it is
  /// multiplication, so it goes through the core volume property instead - no
  /// filter, no missing dependency, and it works on any mpv build.
  double _rgFactor = 1.0;

  /// Read the gain tags mpv parsed for the track that just opened.
  Future<void> _readReplayGain(GxTrack t) async {
    if (_rg == GxReplayGain.off) {
      _rgFactor = 1.0;
      // Switching it off has to give the volume back, not only stop applying a
      // gain: the factor is part of the volume, so it is re-applied either way.
      await _applyVolume();
      return;
    }
    final raw = await backend.property('metadata');
    final tags = gxParseReplayGainMetadata(raw);
    final album = _rg == GxReplayGain.album;
    final db = gxReplayGainDb(tags, album: album);
    // The peak belongs to the same tag set as the gain: album gain with album
    // peak, track with track, and the other one when the file carries only one.
    final peak = album
        ? (tags.albumPeak ?? tags.trackPeak)
        : (tags.trackPeak ?? tags.albumPeak);
    final applied = db == null ? null : gxClippedGainDb(db, peak);
    _rgFactor = applied == null ? 1.0 : gxGainFactor(applied);
    await _applyVolume();
  }

  /// Push the current EQ bands to the backend and re-apply volume (preamp).
  Future<void> applyEq() async {
    await backend.setFilter(eq.toMpvFilter());
    await _applyVolume();
    onChanged();
  }

  Future<void> dispose() async {
    sleep.cancel();
    await backend.dispose();
  }
}
