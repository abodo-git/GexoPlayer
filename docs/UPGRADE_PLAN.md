# GexoPlayer upgrade plan (professional player)

Starting point (v0.2.0): playlist, themes, 10-band EQ, M3U, persisted state. About 1,600 lines. Tag-blind (titles are file names), no cover art, no search, no queue, no media-session integration, never run on a device, UI untestable without libmpv.

Working loop for every chunk: implement -> unit tests -> widget tests with real fonts -> screenshots inspected by eye -> independent re-run of the whole suite -> commit -> next chunk. Anything that needs a real device or ears is listed under "Unverified" in the changelog, not claimed.

## Phases

| # | Theme | Items | Status |
|---|---|---|---|
| 1 | Foundation + library feel | AudioBackend seam (fake backend for tests/screens), tag + cover art reading off the UI isolate, search, sort, play-next queue, sleep timer, playback speed, mute, keyboard shortcuts, ListTile ink fix | done (v0.3.0) |
| 2 | Playback quality | gapless/prefetch (done), ReplayGain track/album (done), A-B loop (done), missing/unreadable file skip + mark (done); remaining: crossfade, per-track resume for long files, audio-device selection | v0.4.0 partly done |
| 3 | Library | JSON-indexed library (incremental rescan by mtime, removes vanished files), Albums grid with covers / Artists / Folders, favorites, recently played, named playlists (done, v0.5.0); remaining: Genres view, SQLite if 50k+ tracks is slow, library-wide search UI | v0.5.0 done |
| 4 | System integration | Android media session via audio_service (notification, lock screen, headset buttons), in-app media keys, command-line/Open-with files (done, v0.6.0, device-unverified); remaining: Windows global media keys (SMTC), tray, single instance, file associations in installer, audio focus check on device | v0.6.0 partly done |
| 5 | Visuals (now-playing screen + accent colour from cover done in v0.7.0; 6 theme presets + accent picker done in v0.8.0; mini mode (layout only, no window resize yet) in v0.9.0; settings sheet + Arabic/RTL for main screen in v0.10.0; remaining: visualizer, mini mode, skins/theme editor) | real spectrum/waveform visualizer (FFT via libmpv/PCM tap), mini mode, now-playing full screen, dynamic colors from cover art, skin system (Winamp-style) with theme editor | |
| 6 | Lyrics + tags | .lrc synced lyrics with tap-to-seek (done, v0.7.0); remaining: embedded lyrics tags, tag editor, cover search/replace | partly done |
| 7 | Polish + release | Arabic/English UI (RTL), settings screen, accessibility pass, icon, installer (MSIX), signed Android build, perf profile on 50k tracks | |

## Test strategy
- Pure-Dart core (playlist, sort, search, queue, sleep timer, state, EQ, M3U) unit tested.
- Tag reader tested against real files generated with ffmpeg (mp3 with cover, flac, untagged, corrupt).
- AudioEngine tested with FakeBackend: auto-advance, queue, restore without autoplay, volume/mute/speed/preamp wiring, sleep timer.
- Widget tests drive the real PlayerPage with FakeBackend (taps, keyboard, search, menus).
- Screenshots: `SHOTS_DIR=/tmp/shots flutter test test/player_ui_test.dart` writes PNGs for phone and desktop in both themes; they are reviewed by eye each chunk (docs/screenshots).
- CI runs analyze + tests on every push, builds APK/AAB/Windows zip on tags.
- Needs a human/device: real audio output, EQ by ear, Android background playback, Windows media keys. Tracked as "Unverified".

## Status as of v0.13.0

Done: phases 1 to 4 and most of 5 and 6 (see above), plus themes, mini mode, settings, Arabic/RTL, app icon, genres, per-track resume.
Tag editor ships as app-side overrides (v0.14.0; does not write into files). Not done: crossfade, visualizer (no PCM tap yet, so no honest FFT), Windows media keys/tray/single instance/installer, signed Android build, MSIX, SQLite index.

- **Media session ended state** (not done, named so it is not lost): when a queue
  finishes, the session port still publishes `ready`, so the notification offers
  a play button for something that is over. `MediaSessionPort.publish()` carries
  no completion signal and the engine advances as soon as a track completes, so
  the port cannot know it ended: this needs a field on `publish()` (and on
  `FakeSessionPort` and `GxSessionBinder`) before the port can publish
  `AudioProcessingState.completed`. The notification is device-unverified either
  way, so this is a small lie rather than a broken control.
Unverified on real devices: audio behaviour (gapless, ReplayGain, loop, EQ), notification and headset controls, Arabic font rendering, icon on launchers.

- **Decision: now-playing cover vs lyrics vs title.** The cover is min(0.8 x shortest side, height - 281 - 114), floor 80. Three lyric lines is the target with a one-line title; two lines (76px) is the floor at 320x568 with a two-line title. When a title needs a second line the lyrics band gives, not the cover or the controls, so the screen does not become a function of track metadata. Do not "fix" a short lyrics band by shrinking the cover further.
