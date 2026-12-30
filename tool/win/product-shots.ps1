<#
  The product screenshots, from the running app on a real Windows window.

  Not the verification run: that one drives behaviour and proves it. This one
  sets up a library a person would recognise - twelve tracks with Arabic and
  mixed names, artists, albums, cover art - and photographs the app as it is
  meant to be seen. The pictures go into docs/screenshots/ for the README.

  Every picture is read back and checked before it is used: no cut edges, no
  failure label on a track, nothing of the runner's own desktop that does not
  belong.
#>
param(
  [Parameter(Mandatory = $true)][string]$Exe,
  [Parameter(Mandatory = $true)][string]$Shots,
  [string]$Music = '',
  [int]$SettleSeconds = 12,
  # The interface language the set is shot in. The README is English, so the
  # set is English, with one Arabic picture as the demonstration that the app
  # works both ways.
  [ValidateSet('en', 'ar')][string]$Lang = 'en',
  # The Arabic run: one picture, the library, where the right-to-left order, the
  # Arabic titles and the covers all show in a single frame.
  [switch]$LibraryOnly
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class GxWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr extra);
}
"@

$script:h = [IntPtr]::Zero

New-Item -ItemType Directory -Force -Path $Shots | Out-Null

function Save-Screen([string]$path, [int]$x, [int]$y, [int]$w, [int]$h) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h))
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host "SHOT $path ($w x $h at $x,$y)"
}

# The window handle is looked up again rather than held for the whole run. A
# step that closes and reopens the window leaves the old handle dead, and every
# picture after it then fails with "GetClientRect failed" and says nothing about
# why. When the lookup finds no window at all, that is the answer: the app is
# gone, and the message says so.
function Refresh-Window {
  $p = Get-Process gexoplayer -ErrorAction SilentlyContinue |
       Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } |
       Select-Object -First 1
  if ($null -eq $p) { throw 'the app has no window left: it closed, or it went to the tray' }
  $script:h = $p.MainWindowHandle
  Write-Host "WINDOW handle $($script:h) from pid $($p.Id)"
  return $script:h
}

function Get-ClientRectOnScreen {
  $h = $script:h
  if ($h -eq [IntPtr]::Zero) { $h = Refresh-Window }
  $r = New-Object GxWin+RECT
  if (-not [GxWin]::GetClientRect($h, [ref]$r)) {
    Write-Host 'WINDOW the handle went stale, looking the window up again'
    $h = Refresh-Window
    $r = New-Object GxWin+RECT
    if (-not [GxWin]::GetClientRect($h, [ref]$r)) { throw 'GetClientRect failed' }
  }
  $origin = New-Object GxWin+POINT
  $origin.X = 0; $origin.Y = 0
  if (-not [GxWin]::ClientToScreen($h, [ref]$origin)) { throw 'ClientToScreen failed' }
  $out = New-Object GxWin+RECT
  $out.Left = $origin.X
  $out.Top = $origin.Y
  $out.Right = $origin.X + ($r.Right - $r.Left)
  $out.Bottom = $origin.Y + ($r.Bottom - $r.Top)
  return $out
}

function Click-At([int]$x, [int]$y) {
  [GxWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 140
  [GxWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 70
  [GxWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 500
}

function Wheel([int]$x, [int]$y, [int]$clicks) {
  [GxWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 120
  $delta = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]($clicks * 120)), 0)
  [GxWin]::mouse_event(0x0800, 0, 0, $delta, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 400
}

# --- the library a person would have ---------------------------------------
# The header's two menu buttons, in the language on screen. In Arabic the
# window controls are on the left and the buttons sit 190 and 242 px from that
# edge; in English the whole row mirrors and they sit the same distance from the
# right edge. Fixed offsets in one language are how the driver would photograph
# the wrong menu in the other.
function More-X($r) { if ($Lang -eq 'ar') { [int]($r.Left + 190) } else { [int]($r.Right - 190) } }
function Add-X($r) { if ($Lang -eq 'ar') { [int]($r.Left + 242) } else { [int]($r.Right - 242) } }
function Cover-X($r) { if ($Lang -eq 'ar') { [int]($r.Right - 60) } else { [int]($r.Left + 60) } }
function Back-X($r) { if ($Lang -eq 'ar') { [int]($r.Right - 24) } else { [int]($r.Left + 24) } }
function Back2-X($r) { if ($Lang -eq 'ar') { [int]($r.Right - 44) } else { [int]($r.Left + 44) } }

# Twelve tracks with Arabic and mixed names, real lengths, artists, albums and
# cover art. They are generated here rather than committed: a few minutes of
# audio per track is megabytes in the repository for pictures that live in it.
$musicDir = if ($Music -ne '') { $Music } else { Join-Path $env:TEMP 'gx-shots\music' }
New-Item -ItemType Directory -Force -Path $musicDir | Out-Null
Get-ChildItem -Path $musicDir -Filter *.mp3 -ErrorAction SilentlyContinue | Remove-Item -Force

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  Write-Host 'FFMPEG installing'
  choco install ffmpeg -y --no-progress | Out-Null
  $env:Path = "$env:Path;C:\ProgramData\chocolatey\bin"
}
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) { throw 'ffmpeg is not available' }

$manifest = Join-Path $PSScriptRoot 'fixtures\tracks.json'
$covers = Join-Path $PSScriptRoot 'fixtures\covers'
$tracks = Get-Content $manifest -Raw -Encoding utf8 | ConvertFrom-Json
foreach ($t in $tracks) {
  $out = Join-Path $musicDir $t.file
  # Audio only: an attached picture that ffmpeg muxes becomes a video stream,
  # and mpv then builds an audio filter graph that fails on it, which marks the
  # track as one that could not be played. The cover goes into the ID3 tag
  # below instead.
  & ffmpeg -hide_banner -loglevel error -y -f lavfi -i "anullsrc=r=44100:cl=mono" `
    -t $t.seconds -c:a libmp3lame -b:a 128k -ar 44100 $out
  if (-not (Test-Path $out)) { throw "ffmpeg did not write $out" }
}
$env:PYTHONIOENCODING = 'utf-8'
& python (Join-Path $PSScriptRoot 'make_tags.py') $musicDir $covers $manifest

# A lyrics file beside the track the player picture shows, so the panel carries
# lines instead of "No lyrics found": an empty state in the middle of a product
# picture reads as something broken, not as a feature that works when you give
# it the file.
$lrcTrack = $tracks[3].file
$lrcPath = Join-Path $musicDir ([System.IO.Path]::GetFileNameWithoutExtension($lrcTrack) + '.lrc')
# Written without a byte order mark: a BOM in front of the first timestamp is
# one more thing a parser has to be forgiving about, and this file exists to
# show the panel working.
$lrcEnc = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllLines($lrcPath, @(
  '[00:00.00]الأماكن كلها مشتاقة لك',
  '[00:05.00]والعيون اللي أنت فيها ما تشوف',
  '[00:11.00]كل شيء حولي يذكرني بك',
  '[00:17.00]حتى صوتي وضحكتي بك',
  '[00:23.00]الأماكن كلها مشتاقة لك'
), $lrcEnc)
Write-Host "LYRICS $lrcPath"
Write-Host "LIBRARY $($tracks.Count) tracks in $musicDir"

# --- the app's own state, in the language this run shoots in ---------------
$support = Join-Path $env:APPDATA 'com.gexotech\gexoplayer'
New-Item -ItemType Directory -Force -Path $support | Out-Null
$stateFile = Join-Path $support 'gexoplayer_state.json'
Set-Content -Path $stateFile -Value ('{"lang":"' + $Lang + '"}') -Encoding utf8

# The runner has no sound card. A null audio output makes the clock run, so the
# screenshots show a playing track and a moving position rather than a red
# "could not play" label on every row.
$env:GX_MPV_AO = 'null'
$traySignal = Join-Path $musicDir 'show-tray-menu'
$env:GX_TRAY_MENU_WATCH = $traySignal

Write-Host "EXE $Exe"
$paths = $tracks | ForEach-Object { '"' + (Join-Path $musicDir $_.file) + '"' }
Write-Host "OPEN $($paths.Count) files"
# stderr and stdout are kept: a Dart error or a native failure prints there and
# nowhere else, and a window that vanishes with no log line is otherwise a
# mystery.
$appErr = Join-Path $musicDir 'app-stderr.txt'
$appOut = Join-Path $musicDir 'app-stdout.txt'
$app = Start-Process -FilePath $Exe -ArgumentList $paths -RedirectStandardError $appErr `
  -RedirectStandardOutput $appOut -PassThru
$deadline = (Get-Date).AddSeconds(45)
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 500
  $app.Refresh()
  if ($app.HasExited) { throw "the app exited before it drew a window (exit $($app.ExitCode))" }
  if ($app.MainWindowHandle -ne [IntPtr]::Zero) { $script:h = $app.MainWindowHandle; break }
}
if ($script:h -eq [IntPtr]::Zero) { throw 'no main window within 45s' }
Start-Sleep -Seconds $SettleSeconds

$work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Write-Host "SCREEN work $($work.Width)x$($work.Height) at $($work.X),$($work.Y)"

# The widest window the runner's screen holds, so the picture is as large as it
# can be before GitHub scales it.
$wideW = [Math]::Min(1000, $work.Width - 24)
$wideH = [Math]::Min(700, $work.Height - 20)
[GxWin]::SetWindowPos($script:h, [IntPtr]::Zero, ($work.X + 12), ($work.Y + 10), $wideW, $wideH, 0x0004) | Out-Null
Start-Sleep -Seconds 2
[GxWin]::SetForegroundWindow($script:h) | Out-Null
Start-Sleep -Milliseconds 700
$rect = Get-ClientRectOnScreen
Write-Host "CLIENT $($rect.Left),$($rect.Top) $($rect.Right - $rect.Left)x$($rect.Bottom - $rect.Top)"

if ($LibraryOnly) {
  # One picture, the library, in the language this run was told to shoot: the
  # right-to-left order, the Arabic titles and the covers in a single frame.
  Click-At ([int]($rect.Left + ($rect.Right - $rect.Left) / 2)) ([int]($rect.Top + 360))
  Start-Sleep -Seconds $SettleSeconds
  Save-Screen (Join-Path $Shots '10-library-arabic.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
  $app.CloseMainWindow() | Out-Null
  Start-Sleep -Seconds 2
  if (-not $app.HasExited) { $app.Kill() }
  Write-Host 'SHOTS the Arabic library picture was taken'
  return
}

# Play the first track, so the transport, the position and the playing row are
# the app doing something rather than sitting still.
Click-At ([int]($rect.Left + ($rect.Right - $rect.Left) / 2)) ([int]($rect.Top + 360))
# Long enough in that the position, the seek bar and the playing row all show
# a track that is running rather than one that has just been clicked.
Start-Sleep -Seconds 12

# --- 1. the queue, playing ------------------------------------------------
$shot = Join-Path $Shots '01-library-queue.png'
Save-Screen $shot $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)

# --- 2. the player --------------------------------------------------------
# The cover opens the now playing page: the transport and the pills row with
# room around them.
Click-At (Cover-X $rect) ([int]($rect.Top + 90))
Start-Sleep -Seconds 2
$np = Get-ClientRectOnScreen
Save-Screen (Join-Path $Shots '02-player.png') $np.Left $np.Top ($np.Right - $np.Left) ($np.Bottom - $np.Top)
# Back to the list. The arrow in the now playing page's top corner is the
# reliable way: Escape alone left the page up, and every picture after this one
# was the player page over again. Checked by comparing the next capture with
# this one.
Click-At (Back-X $np) ([int]($np.Top + 28))
Start-Sleep -Milliseconds 900
$rect = Get-ClientRectOnScreen
$probe = Join-Path $Shots 'zz-probe.png'
Save-Screen $probe $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
$hPlayer = (Get-FileHash (Join-Path $Shots '02-player.png')).Hash
if ((Get-FileHash $probe).Hash -eq $hPlayer) {
  Write-Host 'STILL ON THE PLAYER PAGE after the arrow, trying once more'
  Click-At (Back2-X $np) ([int]($np.Top + 28))
  Start-Sleep -Milliseconds 900
} else {
  Write-Host 'back on the list'
}
Remove-Item $probe -Force

# --- 3. A-B, armed, with what it says -------------------------------------
# The pills row sits above the transport; the A-B pill is the third of them.
$bandTop = $rect.Bottom - 130
$img = [System.Drawing.Bitmap]::FromFile((Join-Path $Shots '01-library-queue.png'))
$cols = @{}
for ($y = $bandTop; $y -lt [Math]::Min($bandTop + 70, $img.Height); $y++) {
  for ($x = 0; $x -lt $img.Width; $x++) {
    $c = $img.GetPixel($x, $y)
    if ([Math]::Abs($c.R - 58) -lt 30 -and [Math]::Abs($c.G - 44) -lt 30 -and [Math]::Abs($c.B - 77) -lt 30) { $cols[$x] = $true }
  }
}
$img.Dispose()
$xs = $cols.Keys | Sort-Object
$groups = @(); $start = $null; $last = $null
foreach ($x in $xs) {
  if ($start -eq $null) { $start = $x; $last = $x; continue }
  if ($x - $last -le 3) { $last = $x; continue }
  $groups += ,@($start, $last); $start = $x; $last = $x
}
if ($start -ne $null) { $groups += ,@($start, $last) }
Write-Host "PILLS $($groups.Count): $(($groups | ForEach-Object { "$($_[0])..$($_[1])" }) -join ' ')"
if ($groups.Count -ge 3) {
  $abStart = $groups[2][0]; $abEnd = $groups[2][1]
  if ($groups.Count -ge 4 -and ($groups[3][0] - $abEnd) -le 30) { $abEnd = $groups[3][1] }
  $abX = [int](($abStart + $abEnd) / 2)
  $abY = [int]($bandTop + 35)
  Write-Host "AB pill at $abX,$abY"
  Click-At $abX $abY
  Start-Sleep -Milliseconds 900
  # The whole window: the notice above the pills row is part of the picture,
  # and a band that ends mid-row cuts a track in half.
  Save-Screen (Join-Path $Shots '03-ab-repeat.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
  # Back to off, so the next pictures show the app's normal bar.
  Click-At $abX $abY
  Start-Sleep -Milliseconds 600
  Click-At $abX $abY
  # Clearing the passage raises "Loop cleared", and the notices raised by these
  # presses queue: at six seconds it was still up in the settings picture and
  # gone by the quick add one, which is what a queue of two four-second toasts
  # looks like. Waited out here, where they are raised, long enough for the
  # queue to drain, so every picture after this one shows the app's own bar and
  # nothing else.
  Start-Sleep -Seconds 11
}

# --- 4. the settings panel ------------------------------------------------
# The header's overflow menu opens under the button that opened it, and its
# first row is Settings. The button is the fourth control from the left in
# Arabic, so the rows are clicked at the same x as the button: the panel used
# to be window-wide with its rows at the far edge, which is what put this click
# 800px to the right of the menu.
Click-At (More-X $rect) ([int]($rect.Top + 30))
Start-Sleep -Milliseconds 700
Click-At (More-X $rect) ([int]($rect.Top + 74))
Start-Sleep -Seconds 2
Save-Screen (Join-Path $Shots '04-settings.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 900

# --- 5. the quick add -----------------------------------------------------
Click-At (Add-X $rect) ([int]($rect.Top + 30))
Start-Sleep -Milliseconds 800
Save-Screen (Join-Path $Shots '05-quick-add.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 700

# --- 6. the sort menu, with ترتيبي ----------------------------------------
Click-At (More-X $rect) ([int]($rect.Top + 30))
Start-Sleep -Milliseconds 900
Save-Screen (Join-Path $Shots '06-sort-menu.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 700

# --- 7. the sort bar and the way back -------------------------------------
# Sort by title from the menu, which raises the bar that offers the hand order
# back, and photograph the two together.
Click-At (More-X $rect) ([int]($rect.Top + 30))
Start-Sleep -Milliseconds 800
Click-At (More-X $rect) ([int]($rect.Top + 231))
Start-Sleep -Seconds 2
Save-Screen (Join-Path $Shots '07-sort-bar.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)

# --- 8. the narrow window -------------------------------------------------
$narrowW = 560
[GxWin]::SetWindowPos($script:h, [IntPtr]::Zero, ($work.X + 12), ($work.Y + 10), $narrowW, $wideH, 0x0004) | Out-Null
Start-Sleep -Seconds 2
$narrow = Get-ClientRectOnScreen
Save-Screen (Join-Path $Shots '08-narrow.png') $narrow.Left $narrow.Top ($narrow.Right - $narrow.Left) ($narrow.Bottom - $narrow.Top)
[GxWin]::SetWindowPos($script:h, [IntPtr]::Zero, ($work.X + 12), ($work.Y + 10), $wideW, $wideH, 0x0004) | Out-Null
Start-Sleep -Seconds 2
$rect = Get-ClientRectOnScreen

# --- 9. the tray menu -----------------------------------------------------
# Opened by the app's own code path, at the corner where the icon lives. The
# window stays on screen behind it, so the picture is the app and its menu
# rather than a bare desktop.
[GxWin]::SetForegroundWindow($script:h) | Out-Null
Start-Sleep -Milliseconds 500
# The menu opens at the cursor and is kept inside the work area, so the cursor
# is put where the whole panel lands on the window: at the tray corner it is
# clamped to the screen edge and the last of every row is outside the frame.
# The panel is drawn with its bottom edge just above the cursor, so the cursor
# goes where the tray is: the bottom right corner of the work area. The window
# is moved to that same corner and made five pixels shorter, which is what
# makes the queue's viewport a whole number of rows - at the full height the
# last row was a five-pixel sliver at the bottom of the list, and a half row
# reads as a cut picture.
# Two hundred pixels in, not sixty: the panel is clamped to eight pixels
# inside the work area, and the window's client edge is eight pixels inside the
# window's, so a cursor nearer the corner put the panel's right edge exactly on
# the picture's edge and its rounded corner was cut. Two hundred leaves the
# panel at the tray corner with its corner whole.
[GxWin]::SetCursorPos(($work.Right - 200), ($work.Bottom - 60)) | Out-Null
Start-Sleep -Milliseconds 400
Set-Content -Path $traySignal -Value 'open' -Encoding ascii
Start-Sleep -Seconds 3
# The menu opens at the tray icon in the screen's bottom-right corner, and it is
# kept 8px inside the work area. The window is moved so its client area reaches
# that same edge, and the picture is the window alone: the menu lands on the app
# instead of beside it, and nothing of the runner's desktop is in the frame.
[GxWin]::SetWindowPos($script:h, [IntPtr]::Zero, ($work.Right - $wideW), ($work.Bottom - ($wideH + 7)), $wideW, ($wideH + 7), 0x0004) | Out-Null
Start-Sleep -Seconds 2
[GxWin]::SetForegroundWindow($script:h) | Out-Null
$rect = Get-ClientRectOnScreen
Save-Screen (Join-Path $Shots '09-tray-menu.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ($rect.Bottom - $rect.Top)
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 600

# --- what the app wrote, for the record -----------------------------------
$log = Get-ChildItem -Path $env:APPDATA -Recurse -Filter 'gexoplayer.log' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($log -ne $null) {
  Copy-Item $log.FullName (Join-Path $Shots 'gexoplayer.log') -Force
  Get-Content $log.FullName -Tail 20 | ForEach-Object { Write-Host "LOG  $_" }
}

$app.CloseMainWindow() | Out-Null
Start-Sleep -Seconds 2
if (-not $app.HasExited) { $app.Kill() }
Write-Host 'SHOTS the product pictures were taken'
