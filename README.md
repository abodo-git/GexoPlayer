# GexoPlayer

![GexoPlayer, playing a queue](docs/screenshots/library-queue.png)

A fast, keyboard-first music player for Windows, built with Flutter and libmpv.

## What it does

- **A queue and playlists.** Drag to reorder, remove with an undo, save the queue
  as a named playlist, or open a playlist as the queue. Play counts and smart
  lists come from what you actually listen to.
- **A hand order that survives any sort.** Dragging a row writes your order as
  its own state, saved with the library. Sort by title, artist, album, file name
  or length and your order is still there: **My order** is the first line of the
  sort menu, and after any sort a bar offers it back in one tap.
- **A-B repeat.** Press A-B once to set the start, again to set the end and
  loop the passage, again to clear. The pill says which state it is in, in both
  languages.
- **Speed and a sleep timer.** 0.5× to 2× without changing pitch, and a sleep
  timer that fades out over its last five seconds instead of stopping dead.
- **Resume where you left off.** Every file remembers its position, so a
  four-hour mix opens where you stopped it, not at the beginning.
- **Arabic, right to left, with the transport pinned the right way round.** The
  text and the list rows follow the language. Previous stays on the left and
  next on the right in both languages, because that is what a hand expects on a
  transport.

  ![The same library in the Arabic interface, right to left](docs/screenshots/library-arabic.png)

  The same library in the Arabic interface: the list runs right to left, the
  titles and the artists stay in the script they were written in, and the
  transport keeps its direction.
- **A tray menu drawn by the app**, in the app's own colours and font, with the
  same rows as the window and a divider before quit. It opens at the icon,
  closes on Escape or a click elsewhere, and never leaves a stray window behind.
- **Quick add everywhere.** One plus in the header, in every mode and on every
  screen that has room for it, opening the same two flows: add files, add folder.

| | |
|---|---|
| ![The player](docs/screenshots/player.png) | ![The settings panel](docs/screenshots/settings.png) |
| The player, with the transport and the tools row | Every setting in one panel, with a reset that leaves your files alone |
| ![A-B repeat armed](docs/screenshots/ab-repeat.png) | ![The quick add](docs/screenshots/quick-add.png) |
| A-B armed, saying so on the pill | Quick add, under its own button |
| ![The sort menu](docs/screenshots/sort-menu.png) | ![The narrow window](docs/screenshots/narrow.png) |
| The sort menu, with My order marked | The narrow layout, with the same controls |

![The tray menu](docs/screenshots/tray-menu.png)

## Install

From the [latest release](https://github.com/abodo-git/GexoPlayer/releases/latest).

**Windows**

- **Installer** — [GexoPlayer-Setup-0.44.4.exe](https://github.com/abodo-git/GexoPlayer/releases/download/v0.44.4/GexoPlayer-Setup-0.44.4.exe).
  Installs for the current user and adds a Start menu entry.
- **Portable** — [GexoPlayer-windows-x64.zip](https://github.com/abodo-git/GexoPlayer/releases/download/v0.44.4/GexoPlayer-windows-x64.zip).
  This is the portable build: unzip it anywhere and run `gexoplayer.exe`. No
  install, no registry, no files outside its own folder.

**Linux**

- **Debian package** — [GexoPlayer-linux-0.44.3-amd64.deb](https://github.com/abodo-git/GexoPlayer/releases/download/v0.44.3/GexoPlayer-linux-0.44.3-amd64.deb).
  `sudo dpkg -i GexoPlayer-linux-0.44.3-amd64.deb`, then run `gexoplayer`. It
  needs GTK 3, libmpv and an AppIndicator host; apt resolves them.

macOS builds and runs from the same code, on GitHub's macOS runners. There is
no download on the release page: the app is unsigned, so it stays as an
artifact of the [macOS build workflow](https://github.com/abodo-git/GexoPlayer/actions/workflows/macos-build.yml),
for a look rather than for handing to other people.

### About the SmartScreen warning

The builds are not code signed. A certificate costs money every year, and this
project does not have one, so Windows shows "Windows protected your PC" the
first time you run it. Click **More info**, then **Run anyway**. That warning
means "nobody has paid Microsoft to vouch for this file", not "something is
wrong with it". The source for every build is this repository, and the binaries
come from the same pipeline you can read in `.github/workflows/`.

## Keyboard

| Key | What it does |
|---|---|
| `Space` | Play or pause |
| `N` / `P` | Next / previous track |
| `←` / `→` | Seek back / forward 5 seconds |
| `Shift` + `←` / `→` | Seek back / forward 30 seconds |
| `↑` / `↓` | Volume up / down 5% |
| `Ctrl` + `↑` / `↓` | Move the playing track up / down the queue |
| `M` | Mute |
| `S` | Shuffle |
| `R` | Repeat: off, all, one |
| `Ctrl` + `F` or `/` | Search the list you are looking at |
| `Delete` | Remove the playing track |
| `Esc` | Close what is open |
| `Shift` + `/` | The full list, in the app |
| Media keys | Play/pause, next, previous, stop |

## What it does not do

- **The Windows build is the one that has been tested hardest.** The same code
  builds for Linux (a Debian package, with its own window and tray icon and
  media keys through MPRIS) and for Android (an arm64 APK, a preview that has
  not been run on a phone). macOS builds, opens its own window and plays, and
  that was checked by photographing the running app on a real macOS screen. It
  is unsigned and arm64, and it has no download on the release page.
- **No streaming, no accounts, no cloud.** It plays the files you point it at.
- **No video.** Cover art and lyrics are shown; video files are not played.
- **Lyrics need a file.** Synced lyrics come from a `.lrc` file beside the
  track, or from lyrics in the file's own tags. Nothing is fetched. Drop the
  `.lrc` next to the audio file and it is picked up; a track with one beside it
  plays normally from 0.44.3, and on 0.44.2 and earlier it would not play.
- **No code signing**, as above.
- **No automatic updates.** A new release means a new download.

## Build from source

Windows, with [Flutter](https://flutter.dev) 3.50 or newer:

```powershell
git clone https://github.com/abodo-git/GexoPlayer.git
cd GexoPlayer
flutter pub get
flutter build windows --release
```

The exe lands in `build\windows\x64\runner\Release\`. The Windows runner is C++
under `windows/runner/`; everything else is Dart under `lib/`.

Run the tests with `flutter test`. The Windows behaviour that widget tests
cannot see — the window against the taskbar, the tray menu, the direction a
dragged row is drawn in — is driven on a real window by
`tool/win/verify-points.ps1`, which takes screenshots of what it checks.

## License

GexoPlayer is free software under the [GNU General Public License, version 3 or
later](LICENSE). The Windows build bundles libmpv, which is GPL, so the combined
work is GPL too; third-party components and their sources are listed in
[NOTICE](NOTICE).

GexoPlayer is a personal project, written and maintained by Abdalla Gamil.
