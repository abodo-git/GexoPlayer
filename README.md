# GexoPlayer

A fast, Winamp-inspired music player. One Flutter/Dart codebase for **Windows** and **Android** (Linux builds for development). Audio is played by libmpv through [media_kit](https://pub.dev/packages/media_kit): gapless-capable, wide format support.

## Status (v0.40)
- Wide windows (1000 px and up) use a two-pane layout: large cover on the left, playlist and controls on the right
- Now-playing screen (tap the player card): large cover, accent colour taken from the cover art, synced lyrics from a .lrc file next to the track (tap a line to seek), an up-next sheet, and the same seek control as the player
- Named playlists are objects: create, rename, duplicate, delete, export; an editor reorders, retags, filters, removes missing and duplicate tracks, and every removal is undoable
- Arabic is complete and right to left throughout, checked from 280 to 1280 px in both languages
- A library file that cannot be read is kept, never overwritten, and session edits go to a recovery file

### v0.27 - v0.40
One release covering 22 version increments and 200 commits, published as v0.40.0.
- Playlists: named playlists with their own M3U export, an editor that reorders, retags, filters, and removes missing and duplicate tracks, smart lists built from play counts, add-to-playlist from any library row or selection, and one batched undo per removal
- Queue and now playing: an up-next sheet with "Playing 3 of 12", one seek control shared by both screens with a drag preview, cover art in queue rows, and Play next from the library
- Library: search across titles, artists, albums and genres that handles Arabic, removing tracks with the consequence stated and an undo, long-press multi-select
- Keyboard: move and delete in the playlist editor, a cheat sheet from "?" or the menu, and hints only when a hardware keyboard is attached
- Arabic and layout: every label translated with a test that fails on a gap, right-to-left modals and library page, Latin names inside Arabic text read in their own direction, layouts measured at 280, 320, 360, 999, 1000 and 1280 px in both languages
- Data safety: an unreadable library file is moved aside and kept, session edits go to a recovery file, state is flushed when the app leaves the foreground, and a vanished folder removes nothing until a listing fails
- Android: notification permission asked at the first start of playback, Stop in the notification ends the session, a call pauses the music and gives it back, the sleep timer fades over its last five seconds
- Consistency: destructive actions get their own tone and a trash icon, contrast checked across themes, empty states offer their fix, toasts no longer land behind sheets

### v0.26
- The now-playing screen has favorite and add-to-playlist buttons, so a track can be filed without leaving it
- Deleting a playlist can be undone from the snackbar; the sheet closes first so the Undo button is reachable
- A duplicate playlist name is now refused inside the rename and new-playlist dialogs, under the field, instead of a message hidden behind the sheet

### v0.25.2
- The queue selection bar and the track menu are in the layout sweep too: 24 cases each across six widths, two text scales and both languages

### v0.25.1
- The playlist sheet is now covered by the same layout sweep as the rest of the app: 280, 320, 360, 999, 1000 and 1280 px wide, text scale 1.0 and 1.6, English and Arabic, with long names, duplicates and missing files in the fixture
- The product name in the header shrinks to fit instead of truncating, so it stays whole even at 280 px with large text

### v0.25
- Library-wide search: the magnifier in the library searches titles, artists, albums and genres across the whole collection, with Play all and Add to queue on the results

### v0.24
- Keyboard cheat sheet: "?" or the overflow menu lists every shortcut the player listens for, including the queue-editing ones

### v0.23
- A playlist marks tracks whose files are gone with a warning icon, and "Remove missing" clears them out
- "Remove duplicates" clears repeated tracks from a playlist, keeping the first copy

### v0.22
- Smart lists that build themselves: Favorites, Recently played, Most played and Recently added, in the playlist sheet and the library Playlists tab
- Play counts and last-played times are tracked per track and saved with the library, so Most played is real listening history rather than a guess

### v0.21
- "Add to playlist" from any library track row: pick an existing playlist or create one on the spot
- Narrow phones keep the product name whole in the header: below 520 px the equalizer and appearance buttons move into the overflow menu
- The selection count reads "Selected: 2" in both languages, so the digit lands on the right side in Arabic

### v0.20
- Named playlists are real objects: create, rename, duplicate, delete and switch between them from the playlist chip above the queue
- The queue stays attached to the playlist it came from, so edits show a save button and switching away with unsaved edits asks first
- Every playlist exports to its own M3U; the library Playlists tab can rename and duplicate as well as delete
- Playlist identity survives a rename, and a library file from the old version is migrated on load

### v0.19
- Queue editing: per-track menu with move up, move down, move to top, move to bottom, remove (with Undo) and edit tags
- Multi-select: long-press a track, or use the checklist button in the queue header, then move the selection to the top or remove it in one action with a single Undo
- Keyboard: Ctrl+Up / Ctrl+Down moves the playing track, Delete removes it
- Queue header shows the track count and the total running time; while filtering it shows matches out of the total

### v0.6
- Android media session: notification and lock-screen controls, headset buttons (needs on-device check)
- Media keys while the app is focused; files passed on the command line / Open with start playing

### v0.5
- Library: scan folders (incremental), Albums grid with cover art, Artists, Folders, Favorites (heart), Recent, saved named playlists

### v0.4
- Gapless playback, ReplayGain (track/album), A-B loop, missing or unplayable files are marked and skipped

### v0.3
- Tags and embedded cover art (title, artist, album, length), search (Ctrl+F or /), sort, play-next queue
- Sleep timer, playback speed 0.5x-2x, mute
- Keyboard: Space play/pause, arrows seek/volume, N/P next/previous, S shuffle, R repeat, M mute
- Plan for the professional-player roadmap: docs/UPGRADE_PLAN.md

### Earlier (v0.2)
- Playlist persists across restarts (tracks, position, shuffle/repeat, volume, theme, EQ)
- Compact Winamp-style volume slider in the transport bar
- Six themes (Modern, Classic, Ocean, Sunset, Forest, Light) plus an accent colour picker, saved with your settings
- Mini mode (header button): now playing, seek and transport only, remembered across restarts
- New app icon (Android and Windows); seek and volume sliders announce position and volume to screen readers
- Library Genres tab (grouped by genre tag, biggest first)
- Long tracks (20 min or more) remember where you stopped and resume there
- Tag editor (track menu): title, artist, album, genre, year, track number. Edits are stored by Gexo Player and layered over the file tags; the audio file is not modified
- Windows: media keys and the system media overlay (SMTC via audio_service_win), single instance (a second launch focuses the running window), installer (Inno Setup, built in CI, optional Open with entries)
- Level meter (Settings, experimental, off by default): a scrolling history of real output loudness measured with an mpv astats filter. It is a loudness meter, not a frequency spectrum, and it has not been run against real libmpv yet
- Settings sheet (menu): language (English or Arabic with right-to-left layout), ReplayGain, show remaining time. Arabic covers the player, library, now-playing and equalizer titles and buttons (some messages and EQ band labels are still English)
- 10-band equalizer with the classic Winamp presets and preamp (applied through libmpv)
- Drag-to-reorder playlist, remove per track, clear with Undo
- Add files or whole folders (recursive scan); M3U/M3U8 import and export
- Elapsed/remaining time toggle, resume where you left off
- Core logic (playlist, EQ, M3U, state) is pure Dart and unit tested

## Known limitations
- Every window mode declares the smallest window its layout still reads in, and the Windows window enforces it: mini 560x300, medium 420x600, full 900x620, set before the resize that needs it, so a desktop window cannot be dragged below the layout it was measured for. A test renders each mode at its own floor in both languages and fails on an overflow. Still not handled: that check is overflow only, not every element at its smallest, and the Linux dev build applies no floor at all because the window port is Windows-only.
- The "copy the file name" button on the load-failure banner is verified at the platform channel (the test reads back what the app hands `Clipboard.setData`) and has not been exercised on a real device. The Android clipboard is the same API a desktop build uses, so a device check is still owed.
- The Android notification permission and the media-session controls (Stop ending the session, a call pausing and returning the music) are covered by tests and by CI, not by a phone in hand; a device pass is owed.

## Build
```
flutter pub get
flutter test
flutter run -d windows   # or an Android device
```
Linux desktop needs `libmpv-dev`.

## CI and releases
`.github/workflows/build.yml` runs analyze + tests, then builds on GitHub:
- Android: split-per-ABI APKs and an AAB
- Windows: `GexoPlayer-windows-x64.zip`

Every run uploads artifacts (Actions tab). Pushing a tag like `v0.1.0` also publishes a GitHub Release with the files.
Note: Android release builds are currently signed with the debug key; add a real keystore as repo secrets before publishing to Play.

## Layout
```
lib/core   playlist, track, audio engine (media_kit wrapper), EQ, M3U, persisted state
lib/ui     screens and widgets (player page, equalizer sheet, themes)
docs       architecture and roadmap
```
### One destructive action, one promise
A destructive action reachable from two places carries the same promise and the same undo on both, or one of them is lying. Deleting a playlist from the sheet and from the empty editor both remove the list only, keep the tracks and the files, and offer Undo; the wording that says so lives on the dialog, not only in the code.

### Identifiers inside Arabic text
A filename, a path or a hash is LTR content in an RTL flow, and the bidi algorithm will reorder it without complaint: a name split into two halves renders as the suffix then the name, and no width or count assertion notices. Give the identifier half its own `Directionality(textDirection: TextDirection.ltr)`. This is also why the frames are looked at and not only measured.

See [docs/ROADMAP.md](docs/ROADMAP.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## License

GexoPlayer is free software, licensed under the GNU General Public License,
version 3 or later (GPL-3.0-or-later). The full text is in [LICENSE](LICENSE).
The Windows build bundles libmpv, which is GPL, so the combined work is GPL too;
the third-party components and their sources are listed in [NOTICE](NOTICE).
