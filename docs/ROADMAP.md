# Roadmap

1. **v0.1** (done): basic player, playlist, shuffle/repeat, CI for Windows + Android.
2. **v0.2** (done): persisted state (playlist, position, volume, theme, EQ), compact volume control, Modern/Classic (Winamp-style) themes, 10-band equalizer with Winamp presets + preamp, drag-to-reorder, folder scan, M3U/M3U8 import/export, clear-with-Undo.
3. **v0.3**: Android background playback + notification/media controls, Windows media keys and tray.
4. **v0.4**: tag/metadata reading + cover art, replay gain, crossfade/gapless tuning, real signing keystore for Android.
5. **v0.5**: checked against the tree on 2026-12-17, item by item - see the section below. Two of the four were already built.
6. **v0.6**: full skin system (Winamp-style classic skin look) and theme editor.
7. **v1.0**: media library with search, installer (MSIX), Play Store release, signed builds.

## v0.5, checked against the tree (2026-12-17)

This list sent a cycle to build a feature that already existed, because a
roadmap is a document asserting what does not exist and nothing checked it
against the code. So each item is marked now, with the file or the test that
settles it. The rule for the next list: an item that cannot name the file that
proves it is not on the list.

| item | state | what settles it |
| --- | --- | --- |
| spectrum / visualiser | not built, by decision | the section below records why: it needs a PCM tap, and the only routes to raw samples trade playback for a drawing. What exists instead is a level meter - `lib/core/audio_level.dart`, polled in the engine and drawn by the player |
| mini mode | exists and is covered | `lib/ui/window_mode.dart` (three shapes, mini at 760x410 with a 560x300 floor), drawn through the mini bar in `lib/ui/player_page.dart`, with nine tests in `test/mini_test.dart`, `test/mini_fit_test.dart`, `test/mini_floor_fit_test.dart`, `test/mini_scale_test.dart` and `test/window_mode_test.dart`, plus an Arabic frame in `test/zz_shot_mini_ar_test.dart` |
| app icon refresh | exists | `windows/runner/resources/app_icon.ico` (six sizes) and `assets/tray_icon.png` (32x32) are a custom mark - a purple tile with white bars - not the stock one. Whether it wants a *refresh* is his taste, and it is not a missing item |
| more Classic-theme fidelity (skin textures) | partial | `classicPalette` in `lib/ui/theme.dart` carries the Winamp colours, and no bitmap skin textures exist. The colours are engineering; the textures are design, and he has not asked for them |

The paths in that table are not taken on trust: `test/comment_refs_test.dart`
refuses any path named in the tree that does not exist, and it is in the guard
set, so it runs every cycle. A row whose file is renamed or deleted fails the
line rather than quietly claiming the item is done.

What that leaves: nothing on v0.5 that is both missing and engineering. The one
real item is the skin textures, which is design work he has not asked for, and
the honest next step is the device pass or nothing until he speaks.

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

## Crossfade (built, off by default, 2026-12-16)

Two decoders, one ramp. The next track opens on the spare at silence, the ramp
runs on its own step interval, and at the end the side that rose is the audible
one while the other becomes the spare for next time. The advance has one owner
and a token that names the file it was made from, so a completion arriving late
for a track already advanced from is refused by a fact rather than a flag.

What is measured: the seam itself, as an instrument rather than a listen. Two
known tones rendered through the curve with the gains held per block, the way
the engine writes them - no gap (the lowest 5 ms window anywhere in the seam is
95.5% of a single tone's RMS) and no jump (the largest sample-to-sample step
across the fade is 0.1129, against a bound of 0.1130 built from the two tones'
own slopes weighted by the gains in force; each tone alone steps 0.0627 and
0.0940 away from the fade). A control that hard cuts at the peak of the first
tone steps 0.3256, so the instrument is known to see a seam when there is one.
The ramp had to get denser for that: at forty writes it stepped 0.1318, above
the bound.

Five things that used to go wrong and are now held by tests: a skip during
the fade (it ends the ramp and hands over, one press one track), a pause during
the fade (both sides stop, because pause is about the room), a fade whose
incoming decoder refuses the file (the fade abandons itself and the playing side
keeps its gain), the volume's two writers (the ramp, and the sleep timer's own
fade - now one writer, so a level change during a fade scales the ramp instead
of undoing it), and the second fade in a row.

That last one is the shape a single fade hides. The side that becomes audible
after a handover is the one that was never wired, so its position, its length,
its end and its errors were said to nobody: the track played on and the queue
never moved again. Ten consecutive fades are measured now, and a track shorter
than the fade window is measured as the cut it is - no second decoder, one
step, the same level either side, nothing left open.

What is NOT measured: whether it sounds right. The seam is measured at the
sample level and the states are measured on the fakes; a listen on a real
machine is still the evidence for the ear, and the setting stays off until the
owner asks for it.

## What is left, and why each is waiting

- **Crossfade**: built, behind a setting that defaults off (2026-12-16). It
  needed two decoders open at once, which the backend seam now allows: the next
  track opens on a spare side at zero and the ramp is what brings it up. See
  the section below for what is measured and what is not.
- **Equaliser and level meter on Windows**: measured broken on 2026-12-19. The
  bundled libmpv has no libavfilter, so `af=astats=metadata=1:reset=1` comes back
  `MPV_ERROR_UNSUPPORTED` (run 50473519307, `tool/astats-smoke.ps1` against the
  unswapped DLL of 15,525,902 bytes), and the engine's own guard then refuses to
  play the file when a filter is asked for. The fix is the swap already in the
  repo, `tool/libmpv-swap.ps1`, which is gated to `feat/engine-swap`; it needs the
  smoke to pass and a listen on real hardware before it can ship.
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
