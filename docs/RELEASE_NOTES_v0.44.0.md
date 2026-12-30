# GexoPlayer v0.44.0 - Windows

Windows, plus a phone build of the same code.

Three downloads:

- `GexoPlayer-Setup-0.44.0.exe` - the installer for Windows.
- `GexoPlayer-windows-x64.zip` - the portable Windows build: unzip it anywhere
  and run `gexoplayer.exe`. No install.
- `GexoPlayer-android-0.44.0-arm64.apk` - the phone app, for a 64-bit Android
  device. It is built from the same code on every release and signed with a
  development key, and it has not been through the testing the Windows build
  has. Install it with "install unknown apps" allowed for your file manager.

## The window stays off the taskbar

A maximised window used to cover the whole monitor, taskbar and all, so the
transport bar sat behind it. The window is borderless, which Windows treats as a
popup: it ignores the maximum size it is given on the way in and never asks
before it maximises. So the window is now held inside the screen's work area
after it is placed, and stays maximised, so restore is unchanged. Move the
taskbar to another edge, resize it, or let it auto-hide, and the window follows
the work area as it is now. Nothing is ever drawn behind the taskbar.

## Manual order is its own state

Dragging a row is the hand order, and it is now a state of its own rather than
the absence of a sort. Every drag writes it, it is saved with the library, and
**ترتيبي** (My order) is the first line of the sort menu and the one that is on
by default. After any sort, a bar offers one tap back to the hand order, and the
menu marks the order that is on now. ترتيبي is always selectable: before anything
has been dragged it means the order the tracks were added in, which is a real
order.

The row a person drags no longer flips direction: the drag proxy is told the
language's direction rather than reading it from a context it does not share, so
the handle, the edit and remove buttons and the path all stay where they were
before the drag, during it, and after it, on reordered and refreshed rows too.

## The player bar

- **A-B repeats a passage, and says so.** The pill shows its state in the label:
  **A من** when the start is set, **A-B** while the passage repeats, and back to
  **A-B** when it is cleared. A tooltip says what the next press does, in both
  languages. The rest of the bar is unchanged.
- **The transport does not mirror.** Previous is left and next is right in
  Arabic as well as English: shuffle, previous, play, next, repeat, volume, in
  that order, in both languages. Only the text and the list rows follow the
  language's direction. This is the whole bar: the seek bar, the volume slider,
  the speed and sleep pills, the A-B pill, and every icon that carries a
  direction.
- **A quick add in every mode.** The header carries one plus in every layout that
  has room for it, in the same place and with the same glyph, opening the same
  two flows: add files, add folder. It hangs under its own button in both
  languages and never covers the list, the transport or the seek bar. When the
  row runs out of width the three-dot menu carries the same two rows, so there is
  never a screen with no way to add and never one with two.

## The settings panel

Two rows that did nothing are gone: the start-hidden hint and the copy-log-path
row. In their place:

- **skip duration** - off, 5, 10, 15 or 30 seconds, with the skip buttons
  appearing in the transport when it is on
- **default playback speed** for the next launch
- **remember and resume the last position**, per file, with a switch
- **default repeat** and **default shuffle** for the next launch
- **list font size** - small, normal, large
- **reset all settings**, set apart behind a divider with its own icon and a
  confirmation: it puts the app back as it was installed and leaves the files,
  the playlists and the queue alone

The tray row is a real switch now: the app has a tray icon, it hides to it and
comes back from it.

## The tray menu

The tray menu is drawn by the app instead of by the shell: the app's own colours,
font, rounded corners and padding, an icon on every row, hover, a divider before
**خروج**, and right-to-left in Arabic. The same rows do the same things. It opens
at the icon and stays on the screen, including when the taskbar is on the left or
the window is in a corner; a click elsewhere or Escape closes it; it never takes
focus from the window; and if it cannot be shown there is no stray window left
behind - the system menu answers instead.

## What is not in this release

Nothing else changed. The rest of the app is v0.43.0's.

## Known, unchanged

- **No code signing.** SmartScreen warns on first run, and the warning is the
  only thing it means.
