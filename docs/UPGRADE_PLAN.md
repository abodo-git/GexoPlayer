# GexoPlayer upgrade plan (professional player)

Starting point (v0.2.0): playlist, themes, 10-band EQ, M3U, persisted state. About 1,600 lines. Tag-blind (titles are file names), no cover art, no search, no queue, no media-session integration, never run on a device, UI untestable without libmpv.

Working loop for every chunk: implement -> unit tests -> widget tests with real fonts -> screenshots inspected by eye -> independent re-run of the whole suite -> commit -> next chunk. Anything that needs a real device or ears is listed under "Unverified" in the changelog, not claimed.

## Phases

| # | Theme | Items | Status |
|---|---|---|---|
| 1 | Foundation + library feel | AudioBackend seam (fake backend for tests/screens), tag + cover art reading off the UI isolate, search, sort, play-next queue, sleep timer, playback speed, mute, keyboard shortcuts, ListTile ink fix | done (v0.3.0) |
| 2 | Playback quality | gapless/prefetch (done), ReplayGain track/album (done), A-B loop (done), missing/unreadable file skip + mark (done); remaining: crossfade, per-track resume for long files, audio-device selection | v0.4.0 partly done |
| 3 | Library | JSON-indexed library (incremental rescan by mtime, removes vanished files), Albums grid with covers / Artists / Folders, favorites, recently played, named playlists (done, v0.5.0); remaining: Genres view, library-wide search UI. SQLite is measured and not warranted at 50k tracks - see `docs/MEASUREMENT_NOTES.md` - and the grouping that measurement pointed at is now cached and invalidated by the write itself | v0.5.0 done |
| 4 | System integration | Android media session via audio_service (notification, lock screen, headset buttons), in-app media keys (now decided by `lib/core/media_keys.dart`), command-line/Open-with files (done, v0.6.0, device-unverified); tray and single instance ship, both device-unverified; remaining: Windows global media keys (SMTC delivery), file associations in installer, audio focus check on device. The Windows half is never compiled by a push - see `docs/WINDOWS_UNVERIFIED.md` for the known single-instance gap and the compile-only job that is possible but not enabled | v0.6.0 partly done |
| 5 | Visuals (now-playing screen + accent colour from cover done in v0.7.0; 6 theme presets + accent picker done in v0.8.0; mini mode (layout only, no window resize yet) in v0.9.0; settings sheet + Arabic/RTL for main screen in v0.10.0; remaining: visualizer, mini mode, skins/theme editor) | real spectrum/waveform visualizer (FFT via libmpv/PCM tap), mini mode, now-playing full screen, dynamic colors from cover art, skin system (Winamp-style) with theme editor The visualizer is split: a level meter exists (`lib/core/audio_level.dart`, astats RMS, device-unverified), and a spectrum does not, because there is no PCM tap to feed an FFT. | |
| 6 | Lyrics + tags | .lrc synced lyrics with tap-to-seek (done, v0.7.0); embedded lyrics tags (done for Vorbis/FLAC/MP4 tags; mp3 lyrics are read by `lib/core/id3_lyrics.dart` from a USLT frame or from the TXXX frame ffmpeg writes, because audio_metadata_reader 1.8.1 has no lyrics path in its mp3 parser; an .lrc that is not UTF-8 is read as cp1256 or latin-1 by `lib/core/text_decode.dart`), tag editor, cover search/replace | partly done |
| 7 | Polish + release | Arabic/English UI (RTL), settings screen, accessibility pass, icon, installer (MSIX), signed Android build, perf profile on 50k tracks | |

## Test strategy
- Pure-Dart core (playlist, sort, search, queue, sleep timer, state, EQ, M3U) unit tested.
- Tag reader tested against real files generated with ffmpeg (mp3 with cover, flac, untagged, corrupt).
- AudioEngine tested with FakeBackend: auto-advance, queue, restore without autoplay, volume/mute/speed/preamp wiring, sleep timer.
- Widget tests drive the real PlayerPage with FakeBackend (taps, keyboard, search, menus).
- Screenshots: `SHOTS_DIR=/tmp/shots flutter test test/player_ui_test.dart` writes PNGs for phone and desktop in both themes; they are reviewed by eye each chunk (docs/screenshots).
- Before every push, `tool/gates.sh` runs the gates that watch a whole class rather than a change: the analyze budget (read from build.yml, so the two cannot disagree), the l10n catalogue (an Arabic entry nothing can reach), a11y, the settings/l10n fallback, and the tray and frame rules. Twice in one night a push went out green locally and red in CI because the touched tests looked sufficient; the rule is a script now rather than a thing to remember.
- CI runs analyze + tests on every push, builds APK/AAB/Windows zip on tags.
- Needs a human/device: real audio output, EQ by ear, Android background playback, Windows media keys. Tracked as "Unverified".

## Status as of v0.13.0

Done: phases 1 to 4 and most of 5 and 6 (see above), plus themes, mini mode, settings, Arabic/RTL, app icon, genres, per-track resume.
Tag editor ships as app-side overrides (v0.14.0; does not write into files). Not done: visualizer (no PCM tap yet, so no honest FFT), Windows media keys delivery and the tray on a real machine, installer, signed Android build, MSIX. The SQLite index is not on this list any more: it was measured at fifty thousand tracks and the JSON document loads in under a third of a second.

- **Media session ended state** (done): `publish()` carries `completed`, and
  `sessionPlaybackState` publishes `AudioProcessingState.completed` instead of
  `ready` when it is set. The value comes from `AudioEngine.ended`, which is
  true only when a track finished and the playlist had nowhere to go - not when
  someone pressed stop, and not at the end of a repeat-all round, where the
  playlist wraps instead of returning null. Tested in `test/session_test.dart`
  ("a queue that runs out"), where the port is the one the OS would get. What
  the notification draws for that state is still device-unverified.
Unverified on real devices: audio behaviour (gapless, ReplayGain, loop, EQ), notification and headset controls, Arabic font rendering, icon on launchers.

- **Track fade (done in the engine, off by default):** a track rises over its
  first N seconds and falls over its last N. Not a crossfade - a crossfade
  plays two tracks at once and one stream cannot - and the name says which one
  it is. The boundary contract: the next file is still opened in the completion
  callback with the gapless options the engine already sets, so the fade cannot
  lengthen the gap between tracks. `test/engine_fade_test.dart` asserts the
  backend call sequence (opens, seeks, stops) is identical with the fade on and
  off, which is what makes that a check rather than a promise. What the fade
  buys is a quiet seam instead of an abrupt one; what it costs is the level
  reaching zero at the join, and that is the honest price of a fade without a
  second decoder. The volume is written per envelope step, not per position
  tick, and the test walks the same ramp at four times the tick rate to prove
  the count does not follow the ticks. The settings sheet has the row that
  turns it on (Off, 2, 4, 6 or 8 seconds), saved with the rest of the player
  state, so the choice survives a restart.

- **Decision: now-playing cover vs lyrics vs title.** The cover is min(0.8 x shortest side, height - 321 - 114), floor 80; 321 is 281 plus the 40px the level strip costs (16px of bars, 12px of gap above and below), which the cover gives so the lyrics keep their three lines. Three lyric lines is the target with a one-line title; two lines (76px) is the floor at 320x568 with a two-line title. When a title needs a second line the lyrics band gives, not the cover or the controls, so the screen does not become a function of track metadata. Do not "fix" a short lyrics band by shrinking the cover further.

## Why tray_manager and window_manager are pinned to 0.5.x (not 0.9.x / 0.7.x)

Written down because an old pin with no reason beside it reads as neglect, and
the next person either leaves it forever or upgrades it blind.

- **The pin.** `tray_manager: ^0.5.0` (0.5.3) and `window_manager: ^0.5.0`
  (0.5.2). The current lines are 0.9.x and 0.7.x.
- **Why.** From 0.9.0 tray_manager (and its window_manager peer) compile a
  native core through Dart build hooks (`cnativeapi`, `nativeapi`,
  `nativeapi_flutter`, `native_toolchain_c`) on every `flutter test` run. That
  build runs pkg-config and needs the **GTK3, X11 and Xi development headers**
  on whatever machine runs the tests. Without them no test runs at all - the
  failure is at the native-assets step, before a single test loads, and the
  error is `No package 'gtk+-3.0'` / `No package 'x11'` / `No package 'xi'`.
  A test suite that cannot run is worse than an older API line.
- **What 0.5.x costs.** Nothing at install time and nothing on Windows: the
  plugins are ordinary Flutter plugins compiled by the normal plugin
  registration, with no system packages beyond what the Windows runner already
  needs. On Linux the generated plugin registrant now lists them, so a Linux
  desktop build would need GTK and AppIndicator dev headers (CI does not build
  Linux). The 0.5.x API is the one the newer line marks deprecated, so this is
  an intentional hold, not a version we forgot to bump.
- **What upgrading means.** Not a version bump. The whole of
  `lib/core/tray_windows.dart` is written against the 0.5.x singleton API
  (`trayManager`, `TrayListener`, `Menu`/`MenuItem` from `menu_base`), and
  `lib/core/window_windows.dart` against `windowManager` with `WindowListener`.
  0.9.x replaces these with `TrayIcon.create()` / `Window` objects, listeners
  that return ids, and `ImageAsset.fromAsset`. Plan a rewrite of those two files
  plus the CI test job gaining the three `-dev` packages above, in that order:
  add the headers to CI first, then move the code, then drop the pin.
- **What is not affected.** The rules - which menu a state produces, what each
  line does, what the close button decides, which frame to wear - live in
  `lib/core/tray.dart` and `lib/core/frame.dart` with no plugin imports, and are
  tested as plain Dart. The rewrite touches the port implementations only.
- **Android.** Neither package declares an Android platform (both are
  linux/macos/windows only), and nothing calls them there: the tray and frame
  code is guarded by `traySupportedOn` / `frameSupportedOn`, which are
  Windows-only. So the phone build gains two unused Dart dependencies and no
  plugin, permission or manifest change.
