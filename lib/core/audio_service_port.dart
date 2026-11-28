import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';

import 'media_session.dart';
import 'track.dart';

/// Android media session (notification, lock screen, headset buttons).
class AudioServicePort implements MediaSessionPort {
  @override
  final GxSessionCommands commands = GxSessionCommands();
  late final _Handler _handler;
  final Map<String, Uri?> _artCache = {};

  AudioServicePort._();

  /// Returns null when the platform session cannot start (never throws).
  static Future<AudioServicePort?> init() async {
    try {
      final port = AudioServicePort._();
      port._handler = await AudioService.init(
        builder: () => _Handler(port.commands),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.gexotech.gexoplayer.audio',
          androidNotificationChannelName: 'GexoPlayer playback',
          androidNotificationOngoing: true,
        ),
      );
      return port;
    } catch (_) {
      return null;
    }
  }

  Uri? _art(GxTrack t) {
    final bytes = t.cover;
    if (bytes == null) return null;
    return _artCache.putIfAbsent(t.path, () {
      try {
        final f = File(
          '${Directory.systemTemp.path}/gx_cover_${t.path.hashCode}.img',
        );
        f.writeAsBytesSync(bytes);
        return Uri.file(f.path);
      } catch (_) {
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
      _handler.playbackState.add(
        PlaybackState(
          controls: [
            if (canPrevious) MediaControl.skipToPrevious,
            playing ? MediaControl.pause : MediaControl.play,
            if (canNext) MediaControl.skipToNext,
            MediaControl.stop,
          ],
          systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: track == null
              ? AudioProcessingState.idle
              : AudioProcessingState.ready,
          playing: playing,
          updatePosition: position,
          speed: speed,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    try {
      await _handler.stop();
    } catch (_) {}
  }
}

class _Handler extends BaseAudioHandler with SeekHandler {
  final GxSessionCommands c;
  _Handler(this.c);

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
  @override
  Future<void> stop() => c.stop();
}
