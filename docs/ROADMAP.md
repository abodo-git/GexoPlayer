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

## Where the loop has been since v0.41 (2026-12-15)

Not roadmap items, but the work that made the roadmap readable: everything a
person reads or touches was swept for the things that look like polish and are
not - a string that never reached the catalogue, two spellings of the brand,
three separators between the same two pieces of metadata, a name cut in half
under the track's own name, a separator with nothing after it, a sheet that
made the reader read each line twice, a screen with no time on it, and text
drawn at a hand-picked alpha under the contrast the app already holds itself
to. Each is a commit with a test that fails without it.

The gate grew two things that matter more than any one of them: it runs the
screenshot tests on every shard instead of when someone remembers (66 of them
had been skipped silently, and the first one that ran found a route audit
walking a menu entry that no longer exists), and it prints how many tests ran
and how that compares with the last run, so a suite going quiet is a line
rather than a feeling.

## What is left, and why each is waiting

- **Crossfade**: needs two files open at once. One mpv stream cannot, and the
  fade that exists is a fade at the join, not a crossfade. Honest name, honest
  limit.
- **Spectrum visualiser**: decided, not waiting (2026-12-16). It needs a PCM
  tap for an FFT, and the only routes to raw samples are an mpv audio output to
  a pipe or file, which replaces the real output, or a native tap through
  libmpv that media_kit does not expose. Either one trades playback for a
  drawing, so it is not being built. What exists is a level meter, which is a
  measurement, and it keeps its honest name.
- **Anything device-shaped**: a real Android build, MSIX, the store, audio
  behaviour on real hardware. Off the table by the owner's instruction, and
  nothing here pretends to have measured them.
- **Skins and a theme editor**: the largest remaining item and the least
  daily-visible; six palettes cover the need the roadmap wrote it for.
