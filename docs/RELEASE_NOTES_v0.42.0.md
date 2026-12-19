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

## Known defect, unchanged from v0.41.0

**The equaliser and the level meter do not work on the engine this build
carries.** mpv refuses the filter chain (`af=astats=metadata=1:reset=1`) with
`MPV_ERROR_UNSUPPORTED`, which means the filter is not compiled into the bundled
libmpv, and the app's own guard then refuses to play the file when a filter is
asked for. Turning the equaliser on meets "this track will not play".

This is the same engine v0.41.0 shipped, so nothing regressed here and nothing
about it is new: it is a defect that was already there, measured now rather than
assumed. The fix is a different libmpv build - the swap that exists in the
repository (`tool/libmpv-swap.ps1`) and is disabled. It is not in this release.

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
