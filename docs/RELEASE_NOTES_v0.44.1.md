# GexoPlayer v0.44.1 - Windows

This build replaces v0.44.0, where the Windows build and the Android APK
built from the same code marked any track with its cover art inside the
file as one that could not be played.

A fix for the one thing that broke playback, and the same build for the phone.

Three downloads:

- `GexoPlayer-Setup-0.44.1.exe` - the installer for Windows.
- `GexoPlayer-windows-x64.zip` - the portable Windows build: unzip it anywhere
  and run `gexoplayer.exe`. No install, no registry, no files outside its own
  folder.
- `GexoPlayer-android-0.44.1-arm64.apk` - the phone app, for a 64-bit Android
  device. Built from this same code and signed with a development key. It has
  not been run on a phone yet, so treat it as a preview.

## A track with cover art plays

An MP3 that keeps its cover inside the file keeps it as a second stream, and the
player's audio filter graph failed on that stream. The row went red with
"تعذر التشغيل" and the track would not start. Most tagged files in a normal
library are tagged that way, so for anyone who keeps the art in the files this
was the whole library.

The decoder is now told to ignore the picture stream, and a cover has nothing to
do with whether a track plays.

## The level meter is off on Windows

The measuring filter behind the level meter is the only filter the player adds
on its own, and mpv on Windows could not build it: the track failed with "Audio
filter initialized failed" the moment the now playing page opened. It is not set
on Windows in this build, so nothing it does can mark a good file as broken. It
comes back when there is a filter that works there.

## Everything else is v0.44.0

The window that stays off the taskbar, the hand order that survives any sort,
A-B repeat, speed and sleep timer, resume, the Arabic layout with the transport
pinned the right way round, the tray menu and quick add: all unchanged.

The [README](https://github.com/abodo-git/GexoPlayer#readme) has pictures of
each of them now.
