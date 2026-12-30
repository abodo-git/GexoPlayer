# GexoPlayer v0.44.2 - Windows

This build replaces v0.44.1, where the three-dot menu in the Arabic interface
opened at the far edge of the window with its rows running off it.

Three downloads:

- `GexoPlayer-Setup-0.44.2.exe` - the installer for Windows.
- `GexoPlayer-windows-x64.zip` - the portable Windows build: unzip it anywhere
  and run `gexoplayer.exe`. No install, no registry, no files outside its own
  folder.
- `GexoPlayer-android-0.44.2-arm64.apk` - the phone app, for a 64-bit Android
  device. Built from this same code and signed with a development key. It has
  not been run on a phone yet, so treat it as a preview.

## The three-dot menu opens under its own button

The menu carried a minimum width as wide as the window, copied from the
playlists menu. So the panel was as wide as the window and its rows sat at the
far end of it: in Arabic the button is on the left of the header and the panel
opened hard against the right edge, 640px away, with every row clipped by the
window. The minimum is gone, the panel hugs its own rows and hangs under the
button that opened it, in both languages and in a narrow window.
`test/more_menu_anchor_test.dart` measures where it lands.

## Everything else is v0.44.1

The cover-art fix, the level meter left off on Windows, and the rest of the
player are unchanged.
