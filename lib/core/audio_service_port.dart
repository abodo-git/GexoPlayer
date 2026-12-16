import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:path/path.dart' as p;

import 'app_log.dart';
import 'async_guard.dart';
import 'media_session.dart';
import 'session_controls.dart';
import 'track.dart';

/// Android media session (notification, lock screen, headset buttons).
class AudioServicePort implements MediaSessionPort {
  @override
  final GxSessionCommands commands = GxSessionCommands();
  late final GxAudioHandler _handler;
  final Map<String, Uri?> _artCache = {};

  AudioServicePort._();

  /// Returns null when the platform session cannot start (never throws).
  ///
  /// The session is the notification, the lock screen and the headset buttons,
  /// and the player plays without it, so a failure here is a log line rather
  /// than a notice. It used to be neither: the catch was empty and "no
  /// notification" had no explanation anywhere.
  ///
  /// observed, not enforced: what would enforce it is a test that makes the
  /// platform session refuse and then reads the log line. Nothing here can,
  /// because AudioService.init is a static on the plugin's own class: the only
  /// way to make it fail in a test is to add an indirection inside this class
  /// for a fake to inject through, and an indirection built so a fake can reach
  /// it is a fake of our own making, not the platform's boundary. A green bought
  /// that way would prove the fake, not the player. The promise rests on the
  /// catch below, and the log line it writes is observed in the same way.
  static Future<AudioServicePort?> init() async {
    final port = AudioServicePort._();
    try {
      port._handler = await AudioService.init(
        builder: () => GxAudioHandler(port.commands),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.gexotech.gexoplayer.audio',
          androidNotificationChannelName: 'GexoPlayer playback',
          androidNotificationOngoing: true,
        ),
      );
      return port;
    } catch (e) {
      // write() is the log; it swallows its own failure.
      unawaited(GxAppLog.write('SESSION could not start, no notification, lock '
          'screen or headset buttons this run: $e'));
      return null;
    }
  }

  Uri? _art(GxTrack t) {
    final bytes = t.cover;
    if (bytes == null) return null;
    return _artCache.putIfAbsent(t.path, () {
      try {
        // Built with the platform's own join: a glued separator is a path
        // that works on Linux and is mixed on Windows, and this one is handed
        // to the platform as a file URI for the notification's artwork.
        final f = File(p.join(
          Directory.systemTemp.path,
          'gx_cover_${t.path.hashCode}.img',
        ));
        f.writeAsBytesSync(bytes);
        return Uri.file(f.path);
      } catch (e) {
        // write() is the log; it swallows its own failure.
        unawaited(GxAppLog.write('COVER for "${t.path}" could not be staged '
            'for the notification, it shows no art this run: $e'));
        return null;
      }
    });
  }

  @override
  Future<void> publish({
    required GxTrack? track,
    required bool playing,
    required Duration position,
    required double speed,
    required bool canNext,
    required bool canPrevious,
    required bool completed,
  }) async {
    try {
      _handler.mediaItem.add(
        track == null
            ? null
            : MediaItem(
                id: track.path,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration,
                artUri: _art(track),
              ),
      );
      // Built in session_controls.dart: the compact notification indices are
      // derived from the controls list that was actually built.
      _handler.playbackState.add(
        sessionPlaybackState(
          hasTrack: track != null,
          playing: playing,
          position: position,
          speed: speed,
          canNext: canNext,
          canPrevious: canPrevious,
          completed: completed,
        ),
      );
    } catch (e) {
      // Silent would mean the lock screen and the notification keep the
      // previous track's title until the next update. Nothing the person did
      // is lost, so this is a log, not a notice.
      gxUnawaited(
          GxAppLog.write(
              'SESSION metadata not updated, lock screen may lag: $e'),
          'SESSION metadata update');
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _handler.stop();
    } catch (e) {
      // The session is what a headset button talks to. If it outlives the
      // player, the next press goes nowhere; there is nothing to tell the
      // person, so the line is for whoever reads the log.
      gxUnawaited(
          GxAppLog.write(
              'SESSION not stopped on dispose, headset buttons may be dead: $e'),
          'SESSION stop on dispose');
    }
  }
}

/// What the OS asks the player to do, and what the player tells the OS back.
///
/// Public so the command path can be tested without a phone: a
/// [BaseAudioHandler] is plain Dart, and only [AudioService.init] needs the
/// platform. Stop is the one command with a second half - the engine stops, and
/// the session has to be left empty and idle so the notification goes away.
class GxAudioHandler extends BaseAudioHandler with SeekHandler {
  final GxSessionCommands c;
  GxAudioHandler(this.c);

  @override
  Future<void> play() => c.play();
  @override
  Future<void> pause() => c.pause();
  @override
  Future<void> skipToNext() => c.next();
  @override
  Future<void> skipToPrevious() => c.previous();
  @override
  Future<void> seek(Duration position) => c.seek(position);

  /// Stop, from the notification or the lock screen.
  ///
  /// The engine is stopped first, then the session is emptied and left idle.
  /// The base class's stop would only flip the last state to idle and would
  /// throw if nothing had been published yet, and the item would still be
  /// loaded, so the notification would keep the old track on it.
  @override
  Future<void> stop() async {
    await c.stop();
    mediaItem.add(null);
    playbackState.add(sessionStoppedState());
  }
}
