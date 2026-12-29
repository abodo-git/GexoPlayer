# GexoPlayer v0.43.0 - Windows

Windows only. Two downloads: the installer (`GexoPlayer-Setup-0.43.0.exe`) and the
portable zip (`GexoPlayer-windows-x64.zip`), which needs no install.

## What is new

**The title bar's window controls, four of them.** The bar used to end with two
buttons: a dash that hid the app to the tray, and the X. The dash was doing the
tray's job, so there was no ordinary minimise at all.

It now reads, from the app's controls outwards:

- **the dash** - minimise, down to the taskbar, where a click brings it back
- **a down arrow** - minimise to the tray, off the taskbar, with the tray icon
  as the way back
- **a square** - maximise, and the same button restores; the glyph and the label
  follow the window, so a snap or a double click moves them too
- **the X** - close, unchanged

Each one is its own button with its own label, in both languages, so a screen
reader says which is which: تصغير, تصغير إلى منطقة الإشعارات, تكبير (استعادة
while the window is maximised), إغلاق. Sizes, hit areas and the hover fill are
unchanged, and all four are Tab stops in the order they read.

## One number moved with the row

**The mini strip's smallest width is 580, not 560.** The fourth button needed 36
pixels of the title bar, and at 560 the header came up 15 short. The floor is
the smallest window the layout still reads in, so it moved with the layout
rather than the layout being squeezed to keep a number. Nothing else about the
mini strip changed.

## What is not in this release

Nothing else changed. The rest of the app is v0.42.0's.

## Known, unchanged

- **No code signing.** SmartScreen warns on first run, and the warning is the
  truth: this build is not signed.
- **The equaliser and the level meter do not work on the engine this build
  carries.** The bundled libmpv has no libavfilter, so the filter chain comes
  back `MPV_ERROR_UNSUPPORTED` and the app's guard refuses to play the file when
  a filter is asked for. The fix is the engine swap in the repository, which is
  not in this release.
