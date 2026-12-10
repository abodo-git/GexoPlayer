import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/session_controls.dart';

PlaybackState state({
  required bool hasTrack,
  required bool playing,
  required bool canPrevious,
  required bool canNext,
  bool completed = false,
}) => sessionPlaybackState(
  hasTrack: hasTrack,
  playing: playing,
  position: const Duration(seconds: 30),
  speed: 1.0,
  canNext: canNext,
  canPrevious: canPrevious,
  completed: completed,
);

void main() {
  test('an empty player publishes two controls and stays inside them', () {
    final s = state(
      hasTrack: false,
      playing: false,
      canPrevious: false,
      canNext: false,
    );
    expect(s.controls.length, 2);
    expect(s.androidCompactActionIndices, [0, 1]);
    expect(s.processingState, AudioProcessingState.idle);
  });

  test('a one-track playlist no longer names a control that is not there', () {
    // The binder reports canPrevious/canNext false unless the playlist holds
    // more than one track, so this is what a single track publishes. The old
    // fixed [0, 1, 2] named a third control that the list does not contain.
    final s = state(
      hasTrack: true,
      playing: true,
      canPrevious: false,
      canNext: false,
    );
    expect(s.controls.length, 2);
    expect(s.androidCompactActionIndices, [0, 1]);
    expect(s.androidCompactActionIndices, isNot(contains(2)));
    expect(s.processingState, AudioProcessingState.ready);
  });

  test('many tracks use three of the four controls', () {
    final s = state(
      hasTrack: true,
      playing: true,
      canPrevious: true,
      canNext: true,
    );
    expect(s.controls.length, 4);
    expect(s.androidCompactActionIndices, [0, 1, 2]);
  });

  test('one skip missing still names three controls, and the right ones', () {
    final noNext = state(
      hasTrack: true,
      playing: false,
      canPrevious: true,
      canNext: false,
    );
    expect(noNext.controls.length, 3);
    expect(noNext.androidCompactActionIndices, [0, 1, 2]);

    final noPrevious = state(
      hasTrack: true,
      playing: false,
      canPrevious: false,
      canNext: true,
    );
    expect(noPrevious.controls.length, 3);
    expect(noPrevious.androidCompactActionIndices, [0, 1, 2]);
  });

  test('a queue that ran out publishes completed, not ready', () {
    // The notification used to offer Play for a queue that was over: the
    // engine had stopped, the track was still cued, and every state the port
    // could produce said "ready". This is the state that says otherwise.
    final s = state(
      hasTrack: true,
      playing: false,
      canPrevious: true,
      canNext: true,
      completed: true,
    );
    expect(s.processingState, AudioProcessingState.completed);
    expect(s.playing, isFalse);
    expect(s.controls, contains(MediaControl.play));
  });

  test('completed with nothing loaded is still idle', () {
    final s = state(
      hasTrack: false,
      playing: false,
      canPrevious: false,
      canNext: false,
      completed: true,
    );
    expect(s.processingState, AudioProcessingState.idle);
  });

  test('the transport control is in the compact view in every combination', () {
    for (final hasTrack in [false, true]) {
      for (final playing in [false, true]) {
        for (final canPrevious in [false, true]) {
          for (final canNext in [false, true]) {
            final s = state(
              hasTrack: hasTrack,
              playing: playing,
              canPrevious: canPrevious,
              canNext: canNext,
            );
            final label =
                'hasTrack=$hasTrack playing=$playing '
                'prev=$canPrevious next=$canNext';
            final compact = s.androidCompactActionIndices!;
            expect(compact.length, lessThanOrEqualTo(3), reason: label);
            expect(compact, isNotEmpty, reason: label);
            expect(compact.toSet().length, compact.length, reason: label);
            expect(
              compact.every((i) => i >= 0 && i < s.controls.length),
              isTrue,
              reason:
                  'index past the end of ${s.controls.length} controls: '
                  '$label',
            );
            final transport = s.controls.indexWhere(
              (c) =>
                  c.action == MediaAction.play || c.action == MediaAction.pause,
            );
            expect(transport, isNonNegative, reason: label);
            expect(
              compact,
              contains(transport),
              reason: 'play/pause missing from the compact view: $label',
            );
            final sorted = [...compact]..sort();
            expect(compact, sorted, reason: 'indices out of order: $label');
          }
        }
      }
    }
  });

  test('position, speed and playing are carried through', () {
    final s = state(
      hasTrack: true,
      playing: true,
      canPrevious: true,
      canNext: true,
    );
    expect(s.updatePosition, const Duration(seconds: 30));
    expect(s.speed, 1.0);
    expect(s.playing, isTrue);
    expect(s.systemActions, contains(MediaAction.seek));
  });
}
