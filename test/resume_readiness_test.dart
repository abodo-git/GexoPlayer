import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/audio_engine.dart';
import 'package:gexoplayer/core/backend.dart';
import 'package:gexoplayer/core/state.dart';

/// A restore seeks to the saved position only after the backend says the file
/// can take a seek.
///
/// This was `Future.delayed(400ms)`: a guess at when mpv had finished loading.
/// On a slow open the seek arrived before mpv was ready, mpv dropped it, and the
/// track started at the beginning with nothing said - the person would not
/// notice for a minute. On a fast open every restore paid the wait anyway.
///
/// What these tests do not cover: the real mpv behaviour behind
/// MediaKitBackend.whenSeekable, which needs a native player. Here the backend
/// is a fake whose readiness the test opens by hand.
void main() {
  GxPlayerState state() => GxPlayerState()
    ..tracks = ['/a.mp3', '/b.mp3']
    ..index = 0;

  test('the seek waits for the backend to say the file can take one', () async {
    final fake = FakeBackend()..readyGate = Completer<void>();
    final e = AudioEngine(onChanged: () {}, backend: fake, checkFiles: false);
    await e.restore(state(), resumeAt: const Duration(minutes: 2));

    // Loading is still in progress: no seek yet, however many turns pass.
    await pumpEventQueue();
    expect(fake.seekCount, 0,
        reason: 'a seek before mpv is ready is dropped, which is the bug');

    fake.readyGate!.complete();
    await pumpEventQueue();
    expect(fake.seekCount, 1);
    expect(fake.lastSeek, const Duration(minutes: 2));
  });

  test('a ready backend gets its seek without a timer to wait out', () async {
    final ready = Completer<void>()..complete();
    final fake = FakeBackend()..readyGate = ready;
    final e = AudioEngine(onChanged: () {}, backend: fake, checkFiles: false);
    await e.restore(state(), resumeAt: const Duration(minutes: 2));
    await pumpEventQueue();
    // The old code needed 400ms of wall clock here; the event queue is drained
    // in microseconds, so a passing read means the delay is gone.
    expect(fake.lastSeek, const Duration(minutes: 2));
  });

  test('a track change during a slow open gets no stray seek', () async {
    final fake = FakeBackend()..readyGate = Completer<void>();
    final e = AudioEngine(onChanged: () {}, backend: fake, checkFiles: false);
    await e.restore(state(), resumeAt: const Duration(minutes: 2));
    await e.next(); // the person moved on while the file was still loading
    fake.readyGate!.complete();
    await pumpEventQueue();
    expect(fake.seeks, isNot(contains(const Duration(minutes: 2))),
        reason: 'that seek belongs to a track the person has left');
  });
}
