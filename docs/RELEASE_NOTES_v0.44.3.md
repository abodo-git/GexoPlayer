# GexoPlayer v0.44.3 - Windows

One fix: a track with a lyrics file beside it plays again.

Three downloads:

- `GexoPlayer-Setup-0.44.3.exe` - the installer for Windows.
- `GexoPlayer-windows-x64.zip` - the portable Windows build: unzip it anywhere
  and run `gexoplayer.exe`. No install, no registry, no files outside its own
  folder.
- `GexoPlayer-android-0.44.3-arm64.apk` - the phone app, for a 64-bit Android
  device. Built from this same code and signed with a development key. It has
  not been run on a phone yet, so treat it as a preview.

## A track with an .lrc beside it plays

An .lrc file next to the audio file is how synced lyrics are carried, and the
README tells you to put one there. mpv looks beside the file for a matching text
file and loads an .lrc as a subtitle. On Windows the path the app hands mpv
carries the long-path prefix, mpv could not open the file it built from that,
and the failure arrived as a playback error: the row went red and the transport
stopped a second in. Anyone who keeps lyrics beside their music got a track that
would not play.

The app reads and draws the lyrics itself, so the decoder is now told not to
autoload subtitles at all. A lyrics file has nothing to do with whether a track
plays.

## Everything else is v0.44.2

The three-dot menu that opens under its own button, the cover-art fix, the level
meter left off on Windows, and the rest of the player are unchanged.
