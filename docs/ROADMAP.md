# Roadmap

1. **v0.1** (done): basic player, playlist, shuffle/repeat, CI for Windows + Android.
2. **v0.2** (done): persisted state (playlist, position, volume, theme, EQ), compact volume control, Modern/Classic (Winamp-style) themes, 10-band equalizer with Winamp presets + preamp, drag-to-reorder, folder scan, M3U/M3U8 import/export, clear-with-Undo.
3. **v0.3**: Android background playback + notification/media controls, Windows media keys and tray.
4. **v0.4**: tag/metadata reading + cover art, replay gain, crossfade/gapless tuning, real signing keystore for Android.
5. **v0.5**: spectrum/visualizer, mini mode, app icon refresh, more Classic-theme fidelity (skin textures).
6. **v0.6**: full skin system (Winamp-style classic skin look) and theme editor.
7. **v1.0**: media library with search, installer (MSIX), Play Store release, signed builds.

## v0.3.0 (done)
Backend seam + fake backend, tags + cover art, search, sort, play-next queue, sleep timer, speed, mute, keyboard shortcuts. See docs/UPGRADE_PLAN.md for the phased plan (phases 2-7).

## ReplayGain (in progress, 2026-12-14)

Back in three commits after being withdrawn on 2026-12-07 for doing nothing
while every test passed: the tag reader and its tests, the engine applying a
gain it read after the length arrived, and the switch.

What is measured: the parser (dB, peak limiting, album/track fallback), the
engine's ordering (nothing is read at the open, the read happens when the
length arrives), the three answers kept apart (a failed read is a failure, no
tag is unity, a tag is applied), and the switch surviving a restart.

What is NOT measured: whether the gain between one track and the next sounds
right on a real device. That needs a listen, not a test, and it is waiting for
a word from him. Until then the switch stays off by default and nothing turns
it on.
