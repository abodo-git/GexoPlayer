import 'dart:async';

import 'dart:io';

import 'app_log.dart';
import 'async_guard.dart';
import 'audio_level.dart';
import 'backend.dart';
import 'crossfade.dart';
import 'equalizer.dart';
import 'metadata.dart';
import 'playlist.dart';
import 'replay_gain.dart';
import 'sleep_timer.dart';
import 'state.dart';
import 'track.dart';
import 'track_fade.dart';

/// What one press on the A-B chip did.
///
/// The engine has always known which state a press moved to, and which press it
/// refused. It never said so, and the chip changed a word for two of the three
/// steps and nothing at all for the refusal - so a press at a point that cannot
/// be an end looked like a press that did nothing, and a control that answers
/// nothing is a control that reads as broken. The step is the answer the screen
/// repeats back to the person.
enum GxLoopStep {
  /// A press at or before A, with A already set: no end was set, and nothing
  /// moved. The screen has to say why rather than swallow it.
  refused,

  /// A is set at the point the press happened. The next press sets B.
  startSet,

  /// B is set, the backend is looping, and the playhead is back at A.
  looping,

  /// The loop was cleared. Both points are gone.
  cleared,
}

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

  /// The track reached its end and the queue is about to move on. Called before
  /// the next start, because a track that finished was listened to and the next
  /// one is a different play.
  void Function(GxTrack)? onTrackCompleted;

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
  Duration _trackFade = Duration.zero;
  double _trackGain = 1.0;

  /// ReplayGain's factor for the current track: 1.0 means no gain, and 1.0 is
  /// also what a track with no tags gets. Nothing here is ever a guess.
  double _rgGain = 1.0;
  bool _replayGain = false;
  bool get replayGain => _replayGain;

  /// What the last tag read found, for the log and for tests: null when no
  /// read has happened, empty when the file carries no gain tag.
  String? replayGainNote;
  double get volume => _volume;
  bool _muted = false;
  bool get muted => _muted;
  double _speed = 1.0;
  double get speed => _speed;

  Duration? loopA, loopB;
  bool get looping => loopA != null && loopB != null;

  /// Resume points for long tracks (podcasts, mixes, audiobooks).
  static const resumeMinLength = Duration(minutes: 20);

  /// The length a track has to reach before its position is remembered.
  /// Twenty minutes is the rule for a podcast or a mix; "resume every file" is
  /// the setting, and it lowers this to nothing.
  Duration resumeFloor = resumeMinLength;
  final Map<String, int> resume = {};
  Duration _lastPos = Duration.zero, _lastDur = Duration.zero;
  String? _playingPath;
  GxTrack? _cuedWithoutPlayback;

  /// The track the deck holds, or null when the queue has nothing that could
  /// open.
  ///
  /// Asked of the queue at the moment it is read, not remembered: a flag set by
  /// a past run of skips goes stale the moment the queue changes without the
  /// person - a rescan that finds the folder again, a drive that reconnects, a
  /// file that is restored - and the screen would then say the deck is empty
  /// while it has tracks in it.
  GxTrack? get loadedTrack {
    final t = playlist.current;
    if (t == null) return null;
    final anyPlayable = playlist.tracks.any((x) => !x.missing);
    return anyPlayable ? t : null;
  }

  /// Bumped whenever a track's missing flag changes, so the page knows when the
  /// queue has news for the index without walking the queue on every tick.
  int missingVersion = 0;

  void _noteMissingChanged() => missingVersion++;

  /// Mark a track as one that would not play, and tell the page.
  ///
  /// The same version counter as the missing mark: both change what a row looks
  /// like, and the page re-reads the marks when the number moves.
  void _markFailed(GxTrack? t) {
    if (t == null || t.failed) return;
    t.failed = true;
    _noteMissingChanged();
  }

  /// Clear that mark, because the file played.
  void _clearFailed(GxTrack t) {
    if (!t.failed) return;
    t.failed = false;
    _noteMissingChanged();
  }

  /// Clear the queue's marks for the paths [isThere] says are on disk now.
  ///
  /// A scan has just looked at the disk; the queue has not. Without this the
  /// queue's older flag outlives the newer truth - the file comes back, the
  /// index records it, and the next change anywhere in the queue writes the old
  /// flag back over it. The queue adopts what the scan found, and the rows
  /// un-strike while the person is looking at them.
  void clearMarksWhere(bool Function(String path) isThere) {
    var changed = false;
    for (final t in playlist.tracks) {
      if (!t.missing) continue;
      if (!isThere(t.path)) continue;
      t.missing = false;
      changed = true;
    }
    if (!changed) return;
    _noteMissingChanged();
    onChanged();
  }

  /// True when the queue has tracks in it and not one of them can play.
  ///
  /// The distinction the strip needs: an empty queue and a queue whose files are
  /// all gone both leave nothing loaded, and they are not the same news.
  bool get nothingCanPlay =>
      playlist.tracks.isNotEmpty && !playlist.tracks.any((t) => !t.missing);

  /// Remember where the current track is, if it is long enough to matter;
  /// forget it once it is nearly finished.
  void noteProgress() {
    final path = _playingPath;
    if (path == null || _lastDur < resumeFloor) return;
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
    this.newBackend,
    this.checkFiles = true,
  }) : backend = backend ?? MediaKitBackend() {
    _prepare(this.backend);
    _listen(this.backend);
    sleep = GxSleepTimer(
      // The last five seconds come down rather than stop: the timer exists to
      // end the music while someone is falling asleep, and a cut at full volume
      // is the thing that ends that instead.
      fade: const Duration(seconds: 5),
      onFade: (f) {
        _fade = f;
        gxUnawaited(_applyVolume(), 'VOLUME sleep fade');
        onChanged();
      },
      onFire: () async {
        // Stop recovery from opening the next file after the sleep pause.
        _intendsPlay = false;
        if (this.backend.isPlaying) await this.backend.playOrPause();
        onChanged();
      },
      onTick: onChanged,
    );
  }

  /// The options every decoder gets, whoever it is and whenever it is made.
  ///
  /// They were set on the decoder the engine was constructed with, and the spare
  /// is made later, by newBackend - so the side a fade hands over to was a
  /// decoder without the settings the one it replaced had. One place, called for
  /// both, is the only shape that cannot drift again.
  void _prepare(AudioBackend side) {
    // setOption logs its own failure.
    unawaited(side.setOption('gapless-audio', 'yes'));
    unawaited(side.setOption('prefetch-playlist', 'yes'));
    // No subtitle autoloading. mpv looks beside the file for a matching text
    // file and loads it as a subtitle track; an .lrc beside an audio file is
    // one it recognises. On Windows the path the app hands mpv carries the
    // \\?\ long-path prefix, mpv cannot open the file it builds from it, and
    // that arrives as a playback error - so a person who puts lyrics next to
    // their music got a track that would not play. Measured on a Windows
    // runner: "Can not open external file ...الأماكن.lrc" and the transport
    // stopped. The app reads lyrics itself and draws them; mpv has no reason
    // to open a subtitle at all.
    unawaited(side.setOption('sub-auto', 'no'));
  }

  /// Wire one decoder's streams to the engine.
  ///
  /// Called for the original side in the constructor, and for the spare the
  /// moment it is made. The spare is not a decoration: the fade hands playback
  /// over to it, and from then on its position, its length, its end and its
  /// errors are the only ones that describe what the person is hearing. Wiring
  /// only the first decoder left the second one unheard - no second fade, no
  /// advance when that track ended, its failures silent - and every test passed,
  /// because no test ever ran two fades in a row.
  ///
  /// The subscriptions are not cancelled: the engine owns both decoders for the
  /// life of the app and the three end together. That is a lifetime argument,
  /// not an oversight - a page's subscription is the other case, and it is
  /// cancelled in its dispose.
  void _listen(AudioBackend side) {
    side.errors.listen((m) {
      // A failure on the side that is not audible is still news about the track
      // the person is about to hear, so it is written to the log rather than
      // dropped. It is not handed to _onPlayError: that one acts on the current
      // track and can start a skip, and a skip during a running ramp is a
      // different decision that nothing here has made.
      if (!identical(side, _audible)) {
        // A failure on the side a fade is carrying the person to ends that
        // fade. Handing over to a side with nothing playing is worse than a
        // cut: they get silence while the screen says playing.
        if (_fading && identical(side, _spare)) {
          gxUnawaited(_abortFade(m), 'CROSSFADE aborted by the side fading in');
          return;
        }
        // write() is the log; it swallows its own failure.
        unawaited(
            GxAppLog.write('PLAYBACK error on a side that is not audible: $m'));
        return;
      }
      // _onPlayError writes the failure to the log and marks the track.
      unawaited(_onPlayError(m));
    });
    side.completed.listen((finishedPath) {
      // A completion is the one event the side that is not audible still has to
      // deliver: the track being left ends after the handover. It is not
      // trusted by which decoder said it, but by the file it names.
      //
      // A completion delivered after a pause may not restart playback.
      if (!_intendsPlay) return;
      // The completion names the file it is about, so a late one for a track
      // the engine already advanced from is refused by a fact rather than by a
      // flag: the token holds the file the last advance was made from.
      if (_advancedFor == finishedPath) return;
      gxUnawaited(
        _advance(auto: true, finished: finishedPath),
        'PLAY next after a track finished',
      );
    });
    side.playingStream.listen((_) {
      if (!identical(side, _audible)) return;
      onChanged();
    });
    side.position.listen((p) {
      if (!identical(side, _audible)) {
        // Where the side fading in has got to. Not where the person is - the
        // audible track is still the one playing - but the handover starts from
        // here, and a position thrown away is a track that restarts at zero.
        _sparePos = p;
        return;
      }
      _lastPos = p;
      if (_applyTrackGain(p)) gxUnawaited(_applyVolume(), 'VOLUME after seek');
      _maybeStartCrossfade(p);
    });
    side.duration.listen((d) {
      if (!identical(side, _audible)) {
        // The length of the file the side fading in has opened, kept for the
        // handover: mpv states a file's length once, when it parses it, and by
        // the time that side is the audible one the sentence has already been
        // said. Dropping it left the next fade measured against a length of
        // zero, which is the one length that never fades.
        _spareDur = d;
        return;
      }
      final firstLength = _lastDur == Duration.zero && d > Duration.zero;
      _lastDur = d;
      if (_applyTrackGain(_lastPos)) {
        gxUnawaited(_applyVolume(), 'VOLUME after a length arrived');
      }
      if (firstLength) {
        // The length arriving is the first evidence that the file has actually
        // been parsed - which is exactly when mpv's metadata can be read. The
        // read used to happen at open(), before there was anything to read, and
        // an empty answer looked like a file with no tags: the feature did
        // nothing and every test passed.
        if (_replayGain) {
          gxUnawaited(_readReplayGain(_playingPath), 'REPLAYGAIN read');
        }
      }
    });
  }

  /// Which side is audible right now.
  ///
  /// Every reader and driver of the player's state goes through here: position,
  /// duration, playing, seek, speed, volume, the A-B loop and the level
  /// filter. Today there is one backend, so this is that backend. The crossfade
  /// brings a second one, and then this is whichever side the person is
  /// hearing; nothing outside this class has to learn which that is. Each
  /// side's streams are wired by [_listen], because a subscription belongs to a
  /// side, not to the audible one.
  AudioBackend get audible => _audible;
  late AudioBackend _audible = backend;

  /// How to make the other side of a fade. Null means no second decoder can be
  /// made, and then there is no fade: a cut is what the app does. It is called
  /// only when a fade is actually about to start and there is no spare, so a
  /// listener with the fade off never pays for a second decoder. A spare
  /// dropped by an aborted fade is replaced the next time a fade starts.
  final AudioBackend Function()? newBackend;

  /// The side a fade is preparing, and the one it will hand over from.
  AudioBackend? _spare;
  bool _fading = false;

  /// What the side that is not audible has said about the file it opened, kept
  /// until the handover makes it the side that is heard.
  ///
  /// [_lastPos] and [_lastDur] belong to the audible track - the fade window is
  /// measured against its length - so the spare's own numbers wait here rather
  /// than overwriting them mid-ramp.
  Duration _sparePos = Duration.zero;
  Duration _spareDur = Duration.zero;

  /// Set when the person asks to leave the track the fade is carrying them to.
  /// The ramp stops at the next step and the handover happens at once, so a
  /// press is answered now rather than at the end of a ramp they no longer
  /// want. The future is how the caller waits for the handover instead of
  /// racing it: a skip that returned while the ramp was still writing would
  /// open the new file on a side that is about to be swapped out.
  bool _fadeJump = false;
  Completer<void>? _fadeDone;

  /// Where the track that was playing when a fade started had got to. Restored
  /// if the fade ends without a handover, because the open on the spare has
  /// overwritten all three with the next track's.
  String? _fadeFromPath;
  Duration _fadeFromPos = Duration.zero;
  Duration _fadeFromDur = Duration.zero;

  /// The file whose fade was refused or whose playback failed while it was
  /// fading in. While the queue sits on it, no fade starts: the file has
  /// already been refused once, and retrying spends latency on the same
  /// answer. Cleared as soon as a different file opens.
  String? _fadeRefusedFor;

  /// The file a backend refused to open, recorded where the refusal happened.
  /// It is the only way to tell a fade that ended with the queue where it
  /// started from one that ended after the queue walked past a missing file.
  String? _lastRefusedPath;

  /// Set when the ramp was abandoned because the side it was fading into
  /// failed. The ramp loop reads it after its last step and returns without
  /// handing over: the swap is the one thing an abandoned fade must not do.
  bool _fadeAborted = false;

  /// How far into the ramp the gains have got. The one volume writer reads it
  /// while a fade runs, so every write during a ramp lands at the ramp's gain
  /// rather than at full scale.
  Duration _rampElapsed = Duration.zero;

  /// The curve the running ramp started with. The setting can change while a
  /// ramp is half done; that applies to the next fade, so the volume writer
  /// reads this and not the setting.
  GxCrossfade _rampCurve = const GxCrossfade(Duration.zero);

  /// The file whose fade was suppressed because a seek had just landed inside
  /// the window. Cleared when the track changes: a drag to the end is not a
  /// request to blend, but the next track is entitled to its own fade.
  String? _fadeSuppressedFor;


  /// How long two tracks overlap when one hands over to the next.
  ///
  /// Zero - the default - is a cut, which is what the app has always done. A
  /// crossfade is a thing to turn on by ear, not by default: a player that
  /// starts blending tracks nobody asked it to blend is the fastest way to make
  /// someone stop using it.
  Duration _crossfade = Duration.zero;
  Duration get crossfade => _crossfade;

  /// The curve a fade of the current length draws. See [GxCrossfade].
  GxCrossfade get crossfadeCurve => GxCrossfade(_crossfade);

  /// The longest fade the engine will accept. Long enough to be a blend, short
  /// enough that a track is not half over before it has started.
  static const maxCrossfade = Duration(seconds: 10);

  Future<void> setCrossfade(Duration d) async {
    _crossfade = d.isNegative
        ? Duration.zero
        : (d > maxCrossfade ? maxCrossfade : d);
    onChanged();
  }

  // one side: the getters answer for the side being heard; the spare is internal
  Stream<Duration> get position => audible.position;
  // one side: same as the position getter above: the side being heard
  Stream<Duration> get duration => audible.duration;
  // one side: playing is a question about the side being heard
  bool get playing => audible.isPlaying;

  /// Whether playback was asked for. Not the same as [playing]: a restore opens
  /// the saved track without playing it, and the difference decides whether a
  /// skip run may start the next file or must only move the selection.
  bool _intendsPlay = false;

  /// The file the last advance was made from. See [_advance].
  String? _advancedFor;

  bool _ended = false;

  /// True when the queue ran out on its own: a track played to its end and
  /// there was nothing to advance to. False for a stop, a pause, or a new
  /// track. From the outside both an end and a stop look like "not playing",
  /// and only one of them is over.
  bool get ended => _ended;
  // --- Level ---------------------------------------------------------------

  /// The audio level, 0..1, for a meter. Nothing is polled until something
  /// listens, and the measuring filter is only in the chain while something
  /// listens.
  ///
  /// Unverified against a real mpv: the property path below is what mpv's
  /// documentation describes for a labelled filter's metadata, and this machine
  /// has no audio output to check it with. See docs/MEASUREMENT_NOTES.md.
  Stream<double> get level => _levelCtl.stream;

  late final StreamController<double> _levelCtl =
      StreamController<double>.broadcast(
        onListen: _startLevel,
        onCancel: _stopLevel,
      );

  final GxLevelMeter meter = GxLevelMeter();
  Timer? _levelTimer;
  bool _levelFilter = false;
  // One retry with the meter dropped, so a filter that cannot start cannot
  // walk the queue marking every track as broken.
  bool _meterDropped = false;

  /// The label the measuring filter carries, so its metadata can be read back
  /// by name rather than by position in the chain.
  static const levelFilterLabel = 'gxlevel';

  /// The property a labelled astats filter publishes its RMS level on, proved
  /// against a real mpv by `tool/level-source-probe.sh`: the lavfi wrapper
  /// prefixes its own keys, so the level sits under `lavfi.astats`, not directly
  /// under the label. Reading `af-metadata/gxlevel/Overall/RMS_level` - the
  /// shape mpv's docs describe for a bare filter - returns nothing at all, and a
  /// meter reading nothing is a meter that never moves.
  static const levelPropertyKey = 'lavfi.astats.Overall.RMS_level';

  /// The full property name, built from the same label the chain carries, so the
  /// path and the filter cannot name different things.
  static String levelProperty([String label = levelFilterLabel]) =>
      'af-metadata/$label/$levelPropertyKey';

  /// Five readings a second is enough for a meter and cheap for mpv to answer.
  static const levelPoll = Duration(milliseconds: 200);

  void _startLevel() {
    _levelTimer ??=
        Timer.periodic(levelPoll, (_) => gxUnawaited(_pollLevel(), 'LEVEL poll'));
    gxUnawaited(_setLevelFilter(true), 'LEVEL filter on');
  }

  void _stopLevel() {
    _levelTimer?.cancel();
    _levelTimer = null;
    meter.reset();
    gxUnawaited(_setLevelFilter(false), 'LEVEL filter off');
  }

  Future<void> _pollLevel() async {
    // No measuring filter in the chain means no level property to read. Asking
    // the player for a property it does not have is what took the process down
    // in the Windows run that found this, so the read only happens when the
    // meter's filter is actually in the chain.
    if (!playing || !_levelFilter) {
      // Not playing is not silence: the bar falls on its own and the reading
      // is recorded as failed, so a caller can tell the two apart.
      _levelCtl.add(meter.step(null));
      return;
    }
    // one side: the meter measures the side being heard
    final raw = await audible.property(levelProperty());
    _levelCtl.add(meter.step(parseDbfs(raw)));
  }

  Future<void> _setLevelFilter(bool on) async {
    // On Windows the measuring filter is not offered at all. mpv there fails
    // the graph ("Audio filter initialized failed!") and the track with it,
    // and the level property the missing filter would have provided is not
    // there to read. A meter that draws nothing is the smaller loss, and it
    // cannot take a track down.
    if (Platform.isWindows) {
      _levelFilter = false;
      return;
    }
    if (_levelFilter == on) return;
    _levelFilter = on;
    // astats measures and passes the audio through untouched, and it is only in
    // the chain while someone is drawing the level.
    // one side: the side being heard; the spare follows below
    await audible.setFilter(_afChain());
    // A meter switched on in the middle of a fade has to reach the side that is
    // about to take over, or it reads a decoder with no measuring filter the
    // moment the handover happens - and a meter reading nothing looks exactly
    // like a quiet passage.
    final spare = _spare;
    if (_fading && spare != null) await spare.setFilter(_afChain());
  }

  /// The audio filter chain: the equaliser when it is on, then the measuring
  /// filter when a meter is listening. One place, so the two cannot each build
  /// a chain and drop the other.
  String _afChain() {
    final parts = <String>[
      if (eq.toMpvFilter().isNotEmpty) eq.toMpvFilter(),
      if (_levelFilter) '@$levelFilterLabel:lavfi=[astats=metadata=1:reset=1]',
    ];
    return parts.join(',');
  }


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
    _replayGain = s.replayGain;
    _trackFade = Duration(milliseconds: s.fadeMs);
    final make = resolve ?? GxTrack.fromPath;
    playlist.tracks
      ..clear()
      ..addAll(s.tracks.map(make));
    playlist.index = s.index;
    playlist.shuffle = s.shuffle;
    playlist.repeat = s.repeat;
    // The hand order, and the sort that was over it. A saved order that does
    // not name every track - an older state, a file added by hand - still
    // restores: the tracks it does name come first in that order, and the rest
    // keep the order they were saved in behind them.
    final known = {for (final t in playlist.tracks) t.path};
    playlist.manualOrder
      ..clear()
      ..addAll(s.manualOrder.where(known.contains));
    for (final t in playlist.tracks) {
      if (!playlist.manualOrder.contains(t.path)) {
        playlist.manualOrder.add(t.path);
      }
    }
    playlist.sort = GxSort.values.asNameMap()[s.sort];
    final current = playlist.current;
    if (current != null) {
      try {
        await _cuePaused(current);
        gxUnawaited(_loadMeta(current), 'TAGS read for the restored track');
        if (resumeAt > Duration.zero) {
          // _seekWhenReady logs its own failure and checks the path again.
          unawaited(_seekWhenReady(current.path, resumeAt));
        }
      } catch (e) {
        // The queue came back but its track did not open: the person sees the
        // right list and nothing plays until they press play themselves.
        // write() is the log; it swallows its own failure.
        unawaited(GxAppLog.write('RESTORE could not open ${current.path}, '
            'queue restored without playback: $e'));
      }
    }
    gxUnawaited(loadAllMetadata(), 'TAGS read for the queue');
    // one side: no spare exists at restore, so there is one side to set
    await audible.setSpeed(_speed);
    await applyEq();
    onChanged();
  }

  /// Marks the queue's rows whose files are not on disk, and says how many.
  ///
  /// At launch nothing has tried to open a file, so a queue that came back from
  /// the saved state draws every row as playable: the last good state, on a
  /// disk that has moved on while the window was closed. This is the same check
  /// [_play] makes before it opens a file, run once over the whole queue. It
  /// marks and it drops nothing - the queue is the person's, and a row that
  /// cannot play says so instead of disappearing from under them.
  ///
  /// One [File.existsSync] per track is cheap on a local disk: 5000 of them took
  /// 19 ms measured. On a network path or a sleeping external drive it is not
  /// cheap at all - the same walk at 1 ms a file is a five second stall, on the
  /// thread that draws the window, at the moment the window opens. So the queue
  /// is walked in slices with the event loop let through between them: rows
  /// light up as the answers come back and the window keeps drawing. The person
  /// sees the marks a moment later; they never see a frozen window.
  Future<int> markMissingFiles({
    bool Function(String path)? exists,
    int chunk = 200,
  }) async {
    if (!checkFiles) return 0;
    final onDisk = exists ?? (String path) => File(path).existsSync();
    // A snapshot: the queue is the person's to change while this runs, and a
    // track taken out of it mid-walk is marked on an object nobody draws.
    final tracks = List<GxTrack>.of(playlist.tracks);
    var gone = 0;
    var changed = false;
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final there = onDisk(t.path);
      if (!there) gone++;
      if (t.missing != !there) {
        t.missing = !there;
        _noteMissingChanged();
        changed = true;
      }
      final last = i == tracks.length - 1;
      if ((i + 1) % chunk == 0 || last) {
        if (changed) onChanged();
        changed = false;
        if (!last) await Future<void>.delayed(Duration.zero);
      }
    }
    return gone;
  }

  /// Resume seeks only once the backend says the file can take one.
  ///
  /// This used to be a fixed 400ms delay: a guess at when mpv had finished
  /// loading. On a slow open the seek arrived early and was dropped, so the
  /// person's track started at the beginning and nothing said so; on a fast one
  /// every open paid the wait anyway. The path is checked again after the wait
  /// because a slow load can outlive the person changing track, and a seek that
  /// lands on the next track would move a track they never asked about.
  Future<void> _seekWhenReady(String path, Duration at,
      {AudioBackend? side}) async {
    // The side the file was opened on, not the side being heard: a fade opens
    // the next track on the spare, and a resume seek sent to the audible side
    // moves the track being faded out while the track that arrives starts at
    // zero. Defaults to the audible side, which is right for a restore, where
    // there is only one.
    final into = side ?? audible;
    try {
      await into.whenSeekable();
      if (_playingPath != path) return;
      await into.seek(at);
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('RESTORE could not seek to $at on $path, '
          'the track starts at the beginning: $e'));
    }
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
    gxUnawaited(loadAllMetadata(), 'TAGS read for the queue');
    // The queue that just arrived has not been looked at, and the walk only
    // finds what it happens to pass over: a playlist with two dead files in the
    // middle showed them as playable until something played past them. The same
    // check the restore makes, over the whole new queue, so the rows say what
    // they are before the person presses anything.
    gxUnawaited(markMissingFiles(), 'FILE check for the new queue');
    onChanged();
  }

  Future<void> addTracks(Iterable<GxTrack> t) async {
    final list = t.toList();
    final first = playlist.tracks.isEmpty;
    playlist.add(list);
    if (first) await _play(playlist.current);
    gxUnawaited(loadAllMetadata(), 'TAGS read for the queue');
    gxUnawaited(markMissingFiles(), 'FILE check for the new queue');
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
    gxUnawaited(loadAllMetadata(), 'TAGS read for the queue');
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

  /// Set while a skip is walking the queue, so the track it lands on does not
  /// clear the notice about the one it passed over.
  bool _skipping = false;

  /// The last track a skip passed over because its file was not there. The
  /// queue moved on; this is what lets the screen say which track it was.
  /// Cleared when the next track is started, so it is a notice about the
  /// transition rather than a permanent mark.
  GxTrack? lastSkipped;

  /// How many tracks the current run of skips has passed over. Reset when a
  /// play starts that the person asked for, so the run is the whole walk from a
  /// press to the first track that opens - which is what the screen reports:
  /// a playlist that opens on five missing files is five, not the last one.
  int skippedInBurst = 0;

  /// Called once when a run of skips finishes, with how many files it passed
  /// over and the first of them. It ends either when a track opens or when the
  /// walk gives up because every file in the list was gone.
  ///
  /// An event rather than a flag: a stored "the run ended" goes stale the moment
  /// the queue changes without the person, and its readers would have to know
  /// which of them is allowed to read it first.
  /// Called when a run of skipped files ends. [exhausted] is true when the run
  /// ended because there was nothing left to try: every track in the queue was
  /// passed over, nothing played, and the words for that are not the words for
  /// a queue that walked past a file and carried on.
  void Function(int skipped, GxTrack? first, bool exhausted)? onSkipRunEnded;

  Future<void> _skipMissing(GxTrack t, {bool forward = true, bool play = true}) async {
    _skipping = true;
    // Counted and named before the walk, not after it: the walk is recursive,
    // so a count written on the way out reaches the screen one skip at a time
    // and the screen would report the first file of a run as if it were the
    // whole run.
    // The name stays the first track the run passed over: that is what the
    // now-playing line reports, and a nested skip must not rename it. The count
    // is the whole run.
    lastSkipped ??= t;
    skippedInBurst++;
    onChanged();
    try {
      // The skip continues the direction the person asked for: pressing
      // previous and landing on a file that is gone must carry on backwards,
      // not turn round and play the track they were trying to leave.
      await _skip(forward, play: play);
    } finally {
      _skipping = false;
    }
    onChanged();
  }

  Future<void> _cuePaused(GxTrack track) async {
    _cuedWithoutPlayback = null;
    _intendsPlay = false;
    _playingPath = track.path;
    // one side: nothing is playing, so there is no second side to cue
    await audible.open(track.path, play: false);
    _cuedWithoutPlayback = track;
  }

  /// Start a fade if this position is inside the window, a fade is on, and
  /// there is a second decoder to fade into.
  ///
  /// This is the second caller of [_advance], and the reason the advance had to
  /// get one owner: it takes the advance early, while the old track is still
  /// playing, so the completion arriving afterwards for that track finds the
  /// token spent.
  void _maybeStartCrossfade(Duration p) {
    if (_fading) return;
    final from = _playingPath;
    if (from == null) return;
    // The file that failed has not been left yet. A fade from here would open
    // the one after it and take the person past a file they were told about
    // without asking them to move: a press of next is the way past it.
    if (playlist.current?.path != null &&
        playlist.current?.path == _fadeRefusedFor) {
      return;
    }
    if (!crossfadeCurve.shouldStart(
      position: p,
      duration: _lastDur,
      afterSeek: _fadeSuppressedFor == from,
    )) {
      return;
    }
    var spare = _spare;
    if (spare == null) {
      spare = newBackend?.call();
      // No way to make a second decoder means no fade. A cut, said plainly.
      if (spare == null) return;
      _spare = spare;
      // Prepared and wired before it is given a file, so it behaves like the
      // decoder it replaces and nothing it says about that file is said to
      // nobody.
      _prepare(spare);
      _listen(spare);
    }
    _fading = true;
    _fadeAborted = false;
    _rampElapsed = Duration.zero;
    _rampCurve = crossfadeCurve;
    _fadeDone = Completer<void>();
    gxUnawaited(_runCrossfade(spare, from), 'CROSSFADE into the next track');
  }

  Future<void> _runCrossfade(AudioBackend spare, String from) async {
    final curve = _rampCurve;
    // The audible track's own numbers, kept across the open: opening the next
    // track on the spare resets the position, the length and the path to that
    // file's, and a fade that ends without a handover must not leave them
    // there. Held on the engine rather than in a local, because the side fading
    // in can fail while the ramp runs and that path arrives from a listener.
    _fadeFromPath = _playingPath;
    _fadeFromPos = _lastPos;
    _fadeFromDur = _lastDur;
    // The advance is taken here, before the old track ends: the playlist and
    // the audible side are briefly different things, which is exactly what the
    // audible door answers.
    try {
      await _advance(auto: true, finished: from, side: spare, level: 0);
    } catch (_) {
      // The other side refused the track. Nothing has been swapped and nothing
      // will be: the side that was playing stays the audible one, its gain goes
      // back to where it was, and the fade is over. The refusal itself has
      // already been reported through the error path the open takes.
      _fading = false;
      _fadeJump = false;
      _rampElapsed = Duration.zero;
      _spareDur = Duration.zero;
      _sparePos = Duration.zero;
      // The queue moved past a file that is not there, and then the track it
      // moved to is playing: nothing to repair. It did not move when the file
      // was there and the decoder refused it, and then the side that was
      // playing is still playing and has to get its own numbers back.
      // Whether the queue is still on the file that was refused. It moved when
      // the file was not there - a missing file is passed over and the next one
      // plays - and then the side that is heard is that new track and there is
      // nothing to repair. It did not move when the file was there and the
      // decoder refused it, and then the track that was playing is still the
      // one playing.
      final refused = _lastRefusedPath;
      if (refused != null && playlist.current?.path == refused) {
        _fadeRefusedFor = refused;
        _restoreAudibleState();
      }
      final done = _fadeDone;
      _fadeDone = null;
      if (done != null && !done.isCompleted) done.complete();
      await _applyVolume();
      onChanged();
      return;
    }
    var elapsed = Duration.zero;
    while (elapsed < curve.fade) {
      if (_fadeJump) break;
      await Future<void>.delayed(curve.stepInterval);
      elapsed += curve.stepInterval;
      _rampElapsed = elapsed;
      // One writer for the volume, so the ramp cannot disagree with the
      // slider, the mute, or the sleep timer's own fade: each of those writes
      // through the same door and the ramp's gains are applied there.
      await _applyVolume();
    }
    if (_fadeAborted) {
      // The side failed while it was fading in. Nothing is swapped: the side
      // that was playing is still the one being heard, and the failed side was
      // stopped and dropped by _abortFade.
      _fadeAborted = false;
      _fadeJump = false;
      return;
    }
    await _adoptSpare(spare);
    final done = _fadeDone;
    _fadeDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// Abandon a running fade because the side it was fading into failed.
  ///
  /// The side that was playing keeps its gain and its audibility; the spare is
  /// stopped and dropped, so the next fade makes a fresh one; and the failure
  /// is reported the way every other playback failure is, through
  /// [_onPlayError], so the person hears the same thing about it that they hear
  /// about any file that will not play.
  Future<void> _abortFade(String message) async {
    if (!_fading) return;
    _fadeAborted = true;
    _fadeJump = true;
    _fading = false;
    _rampElapsed = Duration.zero;
    final spare = _spare;
    _spare = null;
    _spareDur = Duration.zero;
    _sparePos = Duration.zero;
    final done = _fadeDone;
    _fadeDone = null;
    if (spare != null) await spare.stop();
    final failed = playlist.current?.path;
    if (failed != null) {
      // The queue stays on the file that failed, and no fade starts while it
      // sits there. A press of next moves past it; the queue moving back onto
      // it later is a new attempt, not this one.
      _fadeRefusedFor = failed;
      _markFailed(playlist.current);
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('PLAYBACK error on $failed: $message'));
    }
    _restoreAudibleState();
    // Reported, not acted on. _onPlayError's stop-the-player branch is for a
    // failure of the track the person is listening to; this one belongs to the
    // track after it, and stopping the player would take away something that
    // was working with no way to tell why.
    playbackError = message.trim().isEmpty ? 'Playback failed' : message;
    await _applyVolume();
    if (done != null && !done.isCompleted) done.complete();
    onChanged();
  }

  /// Put the engine's state back on the side that is still playing.
  ///
  /// Opening the next track on the spare resets the position, the length and
  /// the path to that file's, and a fade that ends without a handover leaves
  /// them pointing at a file nobody is hearing: the window of the track that is
  /// playing would never open again and the screen would name the wrong file.
  void _restoreAudibleState() {
    final path = _fadeFromPath;
    if (path == null) return;
    _playingPath = path;
    _lastPos = _fadeFromPos;
    _lastDur = _fadeFromDur;
    _spareDur = Duration.zero;
    _sparePos = Duration.zero;
  }

  /// End the ramp now, because the person asked for something the ramp was
  /// still deciding. Returns false when no fade is running, so the caller knows
  /// to take its own path.
  Future<bool> _endFadeNow() async {
    if (!_fading) return false;
    _fadeJump = true;
    final done = _fadeDone;
    if (done != null) await done.future;
    return true;
  }

  /// Hand over: the side that was fading in becomes the audible one, and the
  /// one that was playing becomes the spare for next time.
  Future<void> _adoptSpare(AudioBackend spare) async {
    final old = _audible;
    _audible = spare;
    _spare = old;
    _fading = false;
    _fadeJump = false;
    _fadeSuppressedFor = null;
    // The side taking over reported its length and position while it was fading
    // in, and it will not report them again: the file was parsed once. Adopting
    // them here is what lets the track that just arrived fade out of itself in
    // turn - without it every track after the first played to a hard cut.
    if (_spareDur > Duration.zero) {
      _lastDur = _spareDur;
      _lastPos = _sparePos;
    }
    _spareDur = Duration.zero;
    _sparePos = Duration.zero;
    await old.stop();
    await _applyVolume();
    // ReplayGain's read reads the audible side's tags, so it belongs after the
    // swap: the new track's length arrived while it was still the spare, and
    // the audible-side listener that would have read it has already passed.
    if (_replayGain && _lastDur > Duration.zero) {
      gxUnawaited(_readReplayGain(_playingPath), 'REPLAYGAIN read');
    }
    onChanged();
  }

  /// The one owner of "move to the next track".
  ///
  /// The completion callback is one caller; the crossfade trigger will be the
  /// other, and it has to be the same call rather than a second implementation
  /// of it. Whoever calls this takes the token - the file the advance was made
  /// from - so a second caller arriving about that same file finds it spent.
  /// That is what stops a fade that began before the end from being followed by
  /// a second advance when the end arrives, and it is a fact about which file
  /// was advanced rather than a flag someone has to remember to clear.
  Future<void> _advance({
    required bool auto,
    String? finished,
    AudioBackend? side,
    double level = 1.0,
  }) {
    final from = finished ?? playlist.current?.path;
    final next = playlist.next(auto: auto);
    // The queue running out is not a stop: nobody pressed anything and the
    // track played to its end. Only the playlist knows the difference, so it
    // decides, and the session is told which one happened.
    _ended = next == null;
    _advancedFor = from;
    final finishedTrack = playlist.tracks.firstWhere(
      (t) => t.path == from,
      orElse: () => next ?? playlist.tracks.first,
    );
    if (next != null || _ended) onTrackCompleted?.call(finishedTrack);
    // _play reports its own failure through the same path as a backend error,
    // so the notice lands where a skip lands - and an open that is refused
    // rethrows, so this call cannot be the one that drops it.
    // The future is handed back so a fade can wait for the open before it
    // ramps: a fade into a side that refused the file has nothing to swap to,
    // and finding that out afterwards is too late.
    return _play(next, side: side, level: level);
  }

  Future<void> _play(
    GxTrack? t, {
    bool forward = true,
    bool play = true,
    AudioBackend? side,
    double level = 1.0,
  }) async {
    // The side this track opens on. Everything below names it rather than the
    // audible one, so a fade can open the next track on the other side while
    // the current one is still playing.
    final into = side ?? audible;
    _cuedWithoutPlayback = null;
    clearLoop();
    if (t == null) {
      await into.stop();
      onChanged();
      return;
    }
    _ended = false;
    if (!_skipping) {
      lastSkipped = null;
      skippedInBurst = 0;
    }
    if (checkFiles && !File(t.path).existsSync()) {
      if (!t.missing) _noteMissingChanged();
      t.missing = true;
      // The same path as a backend error, because it is the same news. With a
      // plain skip the notice stayed dark on the build people run: this check
      // catches the missing file before the backend ever sees it, so nothing
      // reached the error stream that used to be the only way the screen heard
      // about a skip.
      await _skipMissing(t, forward: forward, play: play);
      return;
    }
    _skipStreak = 0;
    if (_fadeRefusedFor != null && _fadeRefusedFor != t.path) {
      _fadeRefusedFor = null;
    }
    if (t.missing) _noteMissingChanged();
    t.missing = false;
    playbackError = null;
    // The mark is about the last attempt, so a new attempt clears it here -
    // before the open, not after it. After it would be a race with the failure
    // itself: a side that takes the file and then reports a failure can be
    // marked and then un-marked by the same call that opened it.
    _clearFailed(t);
    noteProgress(); // leaving the previous track
    _lastPos = Duration.zero;
    _lastDur = Duration.zero;
    _playingPath = t.path;
    // The previous track's gain is not this track's gain. Reset before the
    // open, and push the volume when a gain was in force: the backend keeps the
    // number it was last given, so leaving it there would play the new track
    // damped until its own length arrived.
    final hadGain = _rgGain != 1.0;
    _rgGain = 1.0;
    replayGainNote = null;
    if (hadGain) await _applyVolume();
    // Set the level for position zero before the file opens: with a fade on,
    // the first moment of audio is already silence rather than full volume
    // until the first position tick corrects it.
    if (_applyTrackGain(Duration.zero)) await _applyVolume();
    // What was asked for, recorded before the open: an open that fails has to
    // know whether a person pressed play or the app was only restoring a track,
    // and after a throw there is no second chance to ask.
    _intendsPlay = play;
    try {
      await into.open(t.path, play: play);
      // A side that is being faded in starts silent: the ramp is what brings
      // it up, and starting at the app's volume would be a step, not a fade.
      if (side != null) {
        await into.setVolume(level);
        // The rate and the filter belong to the side being heard, and this side
        // is heard from the first step of the ramp, not from the handover: set
        // here, beside the volume the fade already sets, a ramp cannot blend
        // two rates or drop the equalizer halfway through.
        await into.setSpeed(_speed);
        await into.setFilter(_afChain());
      }
    } catch (e) {
      // A backend can refuse the open itself, and that is the same news as an
      // error on its stream: mark it, log it, skip what is gone - the work the
      // escape used to skip entirely. Then rethrow, because the press still
      // failed and the call site is what turns that into a sentence on screen.
      _lastRefusedPath = t.path;
      await _onPlayError('$e');
      rethrow;
    }
    final at = resume[t.path];
    if (at != null) {
      // The same rule as a restore: a seek waits for the backend to say the
      // file can take one, because a seek that arrives early is dropped and the
      // track then starts at the beginning.
      unawaited(
          _seekWhenReady(t.path, Duration(milliseconds: at), side: into));
    }
    if (skippedInBurst > 0 && play) {
      onSkipRunEnded?.call(skippedInBurst, lastSkipped, false);
    }
    onTrackStarted?.call(t);
    if (!t.metaLoaded) gxUnawaited(_loadMeta(t), 'TAGS read for the new track');
    if (t.metaLoaded && t.cover == null) {
      gxUnawaited(_reloadCover(t), 'ART read for the new track');
    }
    onChanged();
  }

  /// Stop the room, not one decoder.
  ///
  /// Stop is about the person's ears the same way pause is: a stop that reaches
  /// only the side being heard leaves the other one playing into a queue that
  /// may not even exist any more. A running fade is abandoned first, because
  /// after a stop there is nothing left to hand over to.
  Future<void> _stopBothSides() async {
    if (_fading) {
      _fadeAborted = true;
      _fadeJump = true;
      _fading = false;
      _rampElapsed = Duration.zero;
      final spare = _spare;
      _spare = null;
      _spareDur = Duration.zero;
      _sparePos = Duration.zero;
      final done = _fadeDone;
      _fadeDone = null;
      if (done != null && !done.isCompleted) done.complete();
      if (spare != null) await spare.stop();
    }
    // one side: the side being heard; the spare was stopped above
    await audible.stop();
  }

  /// A file is missing or failed to play: mark it and move on, but stop
  /// when every track in the list has failed in a row.
  Future<void> _skip(bool forward, {bool play = true}) async {
    onChanged();
    if (++_skipStreak >= playlist.tracks.length) {
      _skipStreak = 0;
      // Every file in the list was passed over: the run ends here, with a
      // missing track still current and nothing loaded.
      _playingPath = null;
      await _stopBothSides();
      onSkipRunEnded?.call(skippedInBurst, lastSkipped, true);
      onChanged();
      return;
    }
    await _play(
      forward ? playlist.next(auto: true) : playlist.previous(),
      forward: forward,
      play: play,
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
    // write() is the log; it swallows its own failure.
    unawaited(GxAppLog.write('PLAYBACK error on ${t.path}: $message'));
    if (!File(t.path).existsSync()) {
      if (!t.missing) _noteMissingChanged();
      t.missing = true;
      // A restored or paused player is not trying to play. Mark the missing
      // file without moving the queue or starting the next one. The play
      // action can resolve the missing file and report what it skipped.
      if (!_intendsPlay) {
        _playingPath = null;
        onChanged();
        return;
      }
      await _skipMissing(t);
      return;
    }
    // A filter the player cannot build fails the track, not the filter, and the
    // meter is the one filter the player adds on its own. So the first failure
    // with the meter on drops the meter and tries the track once more, rather
    // than marking a good file as broken for a bar that draws nothing. Measured
    // on a Windows runner with no sound card, where the meter's graph cannot
    // start: the track came up as one that could not be played.
    if (_levelFilter && !_meterDropped) {
      _meterDropped = true;
      // write() is the log; it swallows its own failure.
      unawaited(
        GxAppLog.write(
          'PLAYBACK error with the meter on: dropping the meter and trying '
          '${t.path} once more',
        ),
      );
      await _setLevelFilter(false);
      final i = playlist.index;
      if (i != null) {
        await playIndex(i);
        return;
      }
    }
    playbackError = message.trim().isEmpty ? 'Playback failed' : message;
    // The file is there and it will not play. It gets a mark of its own, with
    // words of its own: a rescan cannot fix this one, so it is not the missing
    // mark and it does not come with the remove-the-missing offer.
    _markFailed(t);
    _playingPath = null;
    // one side: the track that failed is the one being heard; the other side is the abort path
    await audible.stop();
    onChanged();
  }

  /// The last playback failure, for the interface to say out loud. Cleared
  /// when a track opens. Never written to disk: a failure to play is not a
  /// property of the library.
  String? playbackError;

  /// A-B loop: first call sets A at [pos], second sets B, third clears.
  ///
  /// The step comes back to the caller rather than being inferred from [loopA]
  /// and [loopB], because the two states a person most needs told - the press
  /// that was refused and the press that started the loop - are the two the
  /// fields cannot tell apart from the state before them.
  Future<GxLoopStep> cycleLoop(Duration pos) async {
    if (loopA == null) {
      loopA = pos;
      onChanged();
      return GxLoopStep.startSet;
    }
    if (loopB == null) {
      // An end that is not after the start is not a loop. Swallowing it is what
      // made this chip look dead: a paused track does not move its position, so
      // a second press at the same point set nothing and said nothing, however
      // many times it was pressed.
      if (pos <= loopA!) return GxLoopStep.refused;
      loopB = pos;
      // one side: a loop is dropped when a track opens, so it never spans a fade
      await audible.setAbLoop(loopA, loopB);
      // The playhead is standing on B, so the loop's own next tick takes it to A
      // anyway. Doing it now is the same thing one tick early, and it is the
      // difference between a chip that says it is looping and a player that is:
      // the section is heard again from its start, and the position on screen
      // moves back with it instead of sitting on the end it just set.
      await seek(loopA!);
      onChanged();
      return GxLoopStep.looping;
    }
    clearLoop();
    onChanged();
    return GxLoopStep.cleared;
  }

  void clearLoop() {
    if (loopA == null && loopB == null) return;
    loopA = loopB = null;
    // setAbLoop logs its own failure; the loop state is already cleared.
    // one side: same as setAbLoop: a loop never spans a fade
    unawaited(audible.setAbLoop(null, null));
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
        await _stopBothSides();
        _playingPath = null;
      } else if (wasPlaying) {
        await _play(next);
      } else {
        clearLoop();
        await _cuePaused(next);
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
        await _stopBothSides();
      } else if (wasPlaying) {
        await _play(next);
      } else {
        clearLoop();
        await _cuePaused(next);
      }
    }
    onChanged();
  }

  /// Empty the playlist and stop playback.
  Future<void> clearPlaylist() async {
    _cuedWithoutPlayback = null;
    playlist.clear();
    clearLoop();
    _ended = false;
    _playingPath = null;
    await _stopBothSides();
    onChanged();
  }

  Future<void> playIndex(int i) async {
    playlist.select(i);
    await _play(playlist.current);
  }

  /// A press during a fade is answered by the fade, not beside it.
  ///
  /// The fade has already taken the advance: the queue points at the track
  /// that is rising, and that track is the one a skip forward was asking for.
  /// So a skip forward ends the ramp and hands over - one press, one track,
  /// and nothing opened on a side that is about to be swapped out. A skip
  /// backwards does step the queue back, because the track the person is
  /// leaving is the one behind it.
  Future<void> next() async {
    if (await _endFadeNow()) return;
    return _play(playlist.next());
  }

  Future<void> previous() async {
    if (await _endFadeNow()) {
      return _play(playlist.previous(), forward: false);
    }
    return _play(playlist.previous(), forward: false);
  }

  /// Play or pause. Playing after the queue ended is the user asking for the
  /// track again, so the session goes back to ready instead of staying
  /// completed on a player that is now running.
  Future<void> toggle() async {
    final cued = _cuedWithoutPlayback;
    // one side: the side being heard is toggled first; the spare follows below
    await audible.playOrPause();
    // A fade has two decoders playing at once. Pause is about the room, not
    // about which decoder is louder, so both sides follow: a spare left
    // running would carry the incoming track on into a paused player.
    final spare = _spare;
    if (_fading && spare != null) await spare.playOrPause();
    // one side: the state the person pressed is read from the side they hear
    _intendsPlay = audible.isPlaying;
    if (!_intendsPlay) return;
    _ended = false;
    // A restored or otherwise cued track starts on the first successful play.
    // Later pause/resume toggles belong to that same start.
    if (cued != null &&
        identical(cued, _cuedWithoutPlayback) &&
        identical(cued, playlist.current)) {
      _cuedWithoutPlayback = null;
      if (!cued.missing) onTrackStarted?.call(cued);
    }
  }

  Future<void> seek(Duration d) async {
    _ended = false;
    // A seek that lands inside the fade window is not a request to blend: the
    // next tick would otherwise start a crossfade into the following track
    // because someone dragged to the end. The mark is per track, so the next
    // track still gets its own fade.
    if (crossfadeCurve.shouldStart(position: d, duration: _lastDur)) {
      _fadeSuppressedFor = _playingPath;
    }
    // Mid-ramp the screen is on the incoming track while the outgoing one is
    // still the audible side, so a seek is about the side that is rising.
    final spare = _spare;
    await (_fading && spare != null ? spare : audible).seek(d);
  }

  /// How long the fade at each end of a track lasts. Zero - the default -
  /// leaves gapless playback exactly as it was, which is why the fade is off
  /// until someone asks for it.
  Duration get trackFade => _trackFade;

  /// Turn the track fade on or off.
  ///
  /// This is a fade, not a crossfade: one stream cannot play two tracks at
  /// once, so a track rises over its first [d] and falls over its last [d].
  /// The boundary is untouched - the next file is opened in the completion
  /// callback with the gapless options already set, so the fade cannot lengthen
  /// the gap between tracks. The price is that the level reaches zero at the
  /// join, so the seam is quiet instead of abrupt.
  Future<void> setTrackFade(Duration d) async {
    _trackFade = d.isNegative ? Duration.zero : d;
    _applyTrackGain(_lastPos);
    await _applyVolume();
    onChanged();
  }

  /// Recompute the envelope for [position]; true when the level moved enough
  /// to be worth a volume write.
  bool _applyTrackGain(Duration position) {
    if (_trackFade <= Duration.zero) {
      if (_trackGain == 1.0) return false;
      _trackGain = 1.0;
      return true;
    }
    final g = quantizeFadeGain(
      trackFadeGain(fade: _trackFade, position: position, duration: _lastDur),
    );
    if (g == _trackGain) return false;
    _trackGain = g;
    return true;
  }

  /// Sets the level, 0..1.
  ///
  /// A level above zero lifts the mute: a slider dragged while muted is a
  /// request to hear it, and a level nobody can hear is not what the caller
  /// asked for. A level of zero leaves the mute as it was, since zero is not a
  /// request to hear anything. The media key rules layer states its own
  /// unmute rather than relying on this, so a key press means the same thing
  /// even if this rule ever changes.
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
    // one side: the side being heard; the spare follows below
    await audible.setSpeed(_speed);
    // During a fade the person is hearing both sides, so a rate that landed on
    // one of them would change at the handover rather than now.
    final spare = _spare;
    if (_fading && spare != null) await spare.setSpeed(_speed);
    onChanged();
  }

  Future<void> _applyVolume() async {
    final base = _muted
        ? 0.0
        : _volume * 100 * _fade * _trackGain * eq.preampGain * _rgGain;
    // A ramp is two decoders at two gains, and it is this one function that
    // turns a base level into what each side is told. Every other writer -
    // the slider, mute, the sleep timer's fade - comes through here too, so
    // they scale the ramp instead of undoing it, and a volume change made
    // during a fade is not thrown away by the next step.
    if (_fading) {
      final g = _rampCurve.at(_rampElapsed);
      final spare = _spare;
      if (spare != null) {
        await spare.setVolume((base * g.in_).clamp(0.0, 130.0).toDouble());
      }
      // one side: the ramp writes both sides, one gain each
      await audible.setVolume((base * g.out).clamp(0.0, 130.0).toDouble());
      return;
    }
    // one side: no fade runs here, so there is one side to set
    await audible.setVolume(base.clamp(0.0, 130.0).toDouble());
  }

  /// Turn ReplayGain on or off, and act on it now.
  ///
  /// Turning it on mid-track reads the tags only if the file has already been
  /// parsed; otherwise the length listener does it, which is the one place that
  /// knows the file is loaded.
  Future<void> setReplayGain(bool on) async {
    _replayGain = on;
    if (!on) {
      _rgGain = 1.0;
      replayGainNote = null;
      await _applyVolume();
      onChanged();
      return;
    }
    if (_lastDur > Duration.zero) {
      await _readReplayGain(_playingPath);
    }
    onChanged();
  }

  /// Read this track's gain out of the tags mpv already parsed.
  ///
  /// Three answers, kept apart: a read that failed (no metadata at all) is
  /// logged as a failure; a file with no gain tag gets unity and says so; a tag
  /// gets applied, held under its own peak. None of them invents a level.
  Future<void> _readReplayGain(String? path) async {
    if (!_replayGain || path == null) return;
    final String? raw;
    try {
      // one side: the tags of the side being heard; the spare reads its own at adoption
      raw = await audible.property('metadata');
    } catch (e) {
      replayGainNote = 'the metadata could not be read';
      gxUnawaited(
          GxAppLog.write('REPLAYGAIN read failed on $path, the track plays at '
              'unity: $e'),
          'REPLAYGAIN read failure');
      return;
    }
    if (_playingPath != path) return;
    if (raw == null) {
      replayGainNote = 'the metadata was not there yet';
      gxUnawaited(
          GxAppLog.write('REPLAYGAIN metadata empty on $path, the track plays '
              'at unity'),
          'REPLAYGAIN empty metadata');
      return;
    }
    final tags = gxParseReplayGainMetadata(raw);
    final db = gxReplayGainDb(tags, album: false);
    if (db == null) {
      _rgGain = 1.0;
      replayGainNote = 'no gain tag';
      await _applyVolume();
      return;
    }
    final held = gxClippedGainDb(db, tags.trackPeak);
    _rgGain = gxGainFactor(held);
    replayGainNote = '${held.toStringAsFixed(2)} dB';
    await _applyVolume();
    onChanged();
  }

  /// Push the current EQ bands to the backend and re-apply volume (preamp).
  Future<void> applyEq() async {
    // one side: the side being heard; the spare follows below
    await audible.setFilter(_afChain());
    // Same reason as the speed: both sides are audible during a fade, and a
    // filter that reached only one of them would come and go at the handover.
    final spare = _spare;
    if (_fading && spare != null) await spare.setFilter(_afChain());
    await _applyVolume();
    onChanged();
  }

  Future<void> dispose() async {
    _levelTimer?.cancel();
    _levelTimer = null;
    sleep.cancel();
    // The spare is a decoder with a file open on it. Disposing one of the two
    // leaves the other alive for the life of the process, which is a leak
    // nothing else in the suite can see.
    final spare = _spare;
    _spare = null;
    if (spare != null) await spare.dispose();
    // one side: the side being heard; the spare was disposed above
    await audible.dispose();
  }
}
