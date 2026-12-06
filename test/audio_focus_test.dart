// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_focus.dart';

/// The rules the phone's own events follow.
///
/// A call and a pulled headphone cable look the same from the outside - the
/// music stops - and differ in everything else: one gives the sound back and
/// one must not, because the next thing that would play is a speaker in a quiet
/// room. These are the cases that only show up on hardware, so they are pinned
/// here against the rules rather than against a device.

class _Source implements AudioFocusSource {
  final _ctl = StreamController<GxAudioEvent>.broadcast();
  bool disposed = false;

  @override
  Stream<GxAudioEvent> get events => _ctl.stream;

  void send(GxAudioEvent e) => _ctl.add(e);

  @override
  Future<void> dispose() async {
    disposed = true;
    await _ctl.close();
  }
}

/// The smallest player these rules can drive: it knows whether it is playing
/// and it records what it was asked to do.
class _Player {
  bool playing = true;
  final log = <String>[];

  Future<void> pause() async {
    log.add('pause');
    playing = false;
  }

  Future<void> resume() async {
    log.add('resume');
    playing = true;
  }

  /// What the user does with the play button, which these rules must not undo.
  void userToggles() => playing = !playing;
}

void main() {
  late _Source source;
  late _Player player;
  late GxAudioFocus focus;

  setUp(() {
    source = _Source();
    player = _Player();
    focus = GxAudioFocus(
      source: source,
      isPlaying: () => player.playing,
      pause: player.pause,
      resume: player.resume,
    )..attach();
  });

  tearDown(() => focus.dispose());

  test('a call pauses the music and the end of it gives it back', () async {
    await focus.handle(GxAudioEvent.interruptionBegan);
    expect(player.log, ['pause']);
    expect(player.playing, isFalse);

    await focus.handle(GxAudioEvent.interruptionEnded);
    expect(player.log, ['pause', 'resume']);
    expect(player.playing, isTrue);
  });

  test('an interruption while already paused starts nothing', () async {
    player.playing = false;
    await focus.handle(GxAudioEvent.interruptionBegan);
    expect(player.log, isEmpty, reason: 'there was nothing to stop');

    await focus.handle(GxAudioEvent.interruptionEnded);
    expect(player.log, isEmpty,
        reason: 'the player was paused before the call and stays paused');
  });

  test('headphones out pauses and never comes back on its own', () async {
    await focus.handle(GxAudioEvent.headphonesOut);
    expect(player.log, ['pause']);

    // Even if an interruption ends right after, nothing resumes: the cable is
    // still out, and the sound would land in the room.
    await focus.handle(GxAudioEvent.interruptionEnded);
    expect(player.log, ['pause']);
    expect(player.playing, isFalse);
    expect(focus.pausedByPhone, isFalse);
  });

  test('a user who resumes during a call is not paused again at the end',
      () async {
    await focus.handle(GxAudioEvent.interruptionBegan);
    expect(player.playing, isFalse);

    player.userToggles(); // the user takes the music back mid-call
    expect(player.playing, isTrue);

    // Resume is the same toggle as pause, so an unguarded resume here would
    // stop the music the user just started.
    await focus.handle(GxAudioEvent.interruptionEnded);
    expect(player.playing, isTrue);
    expect(player.log, ['pause'],
        reason: 'the only action taken was the pause at the start of the call');
  });

  test('the source is released with the rules', () async {
    await focus.dispose();
    expect(source.disposed, isTrue);
  });
}
