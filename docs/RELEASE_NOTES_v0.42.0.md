# GexoPlayer v0.42.0 - Windows

Windows only. Two downloads: the installer (`GexoPlayer-Setup-0.42.0.exe`) and the
portable zip (`GexoPlayer-windows-x64.zip`), which needs no install.

350 commits since v0.41.0.

## What is new

**Crossfade.** A fade between tracks, with a setting for its length. It is off by
default: the seam is measured at the sample level and the states are measured on
fakes, but nobody has heard it on a real machine yet, so it ships off and the
setting is there when you want to try it.

**A row for a file that would not play.** A file that is on disk and cannot be
opened used to look like any other row. It now carries the same treatment as a
missing track, with its own words and its own flag, and no "remove the missing
file" offer, because the file is not missing.

**Search answers on the first keystroke.** The search text of every track is now
folded once, after the library loads, instead of on the first letter typed. At
fifty thousand tracks that fold is about 110 ms, and it used to land on the first
keystroke; now the first search costs what every later one costs, about 7 ms.

## What is fixed

- **Opening the player while it is already running brings it back.** If it was
  sitting in the tray, a second launch did nothing visible at all.
- **The second decoder.** Ten defects around the crossfade's spare side: pause
  during a fade, a seek during a fade, a skip during a fade, the volume ramp and
  the sleep fade disagreeing, a fade whose open is refused, a failure on the side
  fading in, the meter's chain, the resume seek, the rate and the filter. One
  place now prepares a decoder and both go through it.
- **Arabic counts.** Six sentences counted tracks, playlists and results in the
  wrong grammatical form; each now counts in the form its number takes.
- **A playlist file with a share path on Windows** is read as the file it names.
- **The log** no longer loses the last lines when the app closes, and a save that
  cannot land says so instead of reverting silently on the next launch.

## Not in this release

**Android.** The release build is signed with the debug configuration, so an APK
would install but would not be a stable update path, and an AAB cannot go to Play
in that state. A real signing keystore is the owner's to buy and hold. Shipping a
half-signed APK would look like an Android release without being one, so this
release is Windows only and says so.

## Known limits

- The installer is **not code signed**, so Windows SmartScreen will warn the first
  time it runs. That is expected for this release, not a fault in the download.
- The crossfade ships **off**; the ear on real hardware is still the missing
  evidence, and the setting stays off until it has been listened to.
- The suite covers 1670 tests on Windows and 72 are skipped: the frame shots and
  the scale probe, which need a directory of screenshots and an environment flag
  rather than being broken.

## License

GPL-3.0-or-later. The Windows build bundles libmpv, which is GPL, so the combined
work is GPL; the third-party components and their sources are listed in NOTICE.
