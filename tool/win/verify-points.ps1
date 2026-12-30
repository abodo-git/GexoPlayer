<#
  The eight points, driven on a real Windows window, with pictures.

  What this can say that test/ cannot: where the window sits against the
  taskbar, what the tray icon's menu looks like when the shell has drawn none of
  it, whether a dragged row keeps its direction, and whether the settings sheet
  is readable with the rows that were added to it.

  First pass: launch, size the window, and photograph it. The points that need a
  click are added once this run has proved the app builds and runs on the
  runner.
#>
param(
  [Parameter(Mandatory = $true)][string]$Exe,
  [Parameter(Mandatory = $true)][string]$Shots,
  [int]$SettleSeconds = 12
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
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint action, uint param, out RECT rect, uint winIni);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr extra);
}
"@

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

function Get-ClientRectOnScreen([IntPtr]$h) {
  $r = New-Object GxWin+RECT
  if (-not [GxWin]::GetClientRect($h, [ref]$r)) { throw 'GetClientRect failed' }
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
  Start-Sleep -Milliseconds 120
  [GxWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [GxWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 700
}

function Save-Zoom([string]$from, [string]$to, [int]$x, [int]$y, [int]$w, [int]$h, [int]$scale = 3) {
  $src = [System.Drawing.Image]::FromFile($from)
  $bmp = New-Object System.Drawing.Bitmap ($w * $scale), ($h * $scale)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
  $g.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, ($w * $scale), ($h * $scale)), (New-Object System.Drawing.Rectangle $x, $y, $w, $h), [System.Drawing.GraphicsUnit]::Pixel)
  $g.Dispose(); $src.Dispose()
  $bmp.Save($to, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host "ZOOM $to"
}

function Mouse-Down([int]$x, [int]$y) {
  [GxWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 100
  [GxWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 80
}

function Mouse-Up() {
  [GxWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 300
}

function Mouse-Move([int]$x, [int]$y) {
  [GxWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 120
}

function Wheel([int]$x, [int]$y, [int]$clicks) {
  [GxWin]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 100
  # mouse_event takes the wheel delta as a UInt32 holding a signed value, so a
  # scroll up (negative delta) has to be handed over as its bit pattern.
  $delta = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]($clicks * 120)), 0)
  [GxWin]::mouse_event(0x0800, 0, 0, $delta, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 500
}

# A failed check is reported and remembered, and the run carries on: one point
# that is still wrong must not cost the pictures of the other seven. The run
# fails at the end if anything failed.
$script:failures = @()
function Assert-That([bool]$condition, [string]$what) {
  if ($condition) { Write-Host "PASS $what" }
  else { Write-Host "FAIL $what"; $script:failures += $what }
}

# --- a track to play, so the transport and the tools row have something ------
$music = Join-Path $env:TEMP 'gx-points'
New-Item -ItemType Directory -Force -Path $music | Out-Null
$wav = Join-Path $music 'tone.wav'
$rate = 22050; $seconds = 90
$samples = $rate * $seconds
$bytes = $samples * 2
$stream = [System.IO.File]::Create($wav)
$writer = New-Object System.IO.BinaryWriter($stream)
$writer.Write([Text.Encoding]::ASCII.GetBytes('RIFF'))
$writer.Write([int](36 + $bytes))
$writer.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
$writer.Write([int]16)
$writer.Write([int16]1)
$writer.Write([int16]1)
$writer.Write([int]$rate)
$writer.Write([int]($rate * 2))
$writer.Write([int16]2)
$writer.Write([int16]16)
$writer.Write([Text.Encoding]::ASCII.GetBytes('data'))
$writer.Write([int]$bytes)
for ($i = 0; $i -lt $samples; $i++) {
  $writer.Write([int16](8000 * [Math]::Sin(2 * [Math]::PI * 440 * $i / $rate)))
}
$writer.Flush(); $writer.Close()
Write-Host "WAV $wav"

# The runner has no sound card, and mpv treats a refused audio device as a
# playback failure: the track is marked failed, the position never moves, and
# every point that needs the playhead to advance is untestable. A null output
# consumes the samples at the same rate as a real one, so the clock runs and
# nothing is heard - which is exactly what a headless machine can offer.
$mpvDir = Join-Path $env:APPDATA 'mpv'
New-Item -ItemType Directory -Force -Path $mpvDir | Out-Null
Set-Content -Path (Join-Path $mpvDir 'mpv.conf') -Value @('ao=null', 'audio-display=no') -Encoding ascii
Write-Host "MPV config $(Join-Path $mpvDir 'mpv.conf')"

# The language he actually uses. A fresh machine opens in English, and every
# screenshot he is meant to read should be the app he has, so the saved state
# is seeded with Arabic before the first launch rather than clicked through:
# the state file is tolerant of the keys it does not find, and the app reads
# this one on the way up.
$support = Join-Path $env:APPDATA 'com.gexotech\gexoplayer'
New-Item -ItemType Directory -Force -Path $support | Out-Null
$stateFile = Join-Path $support 'gexoplayer_state.json'
Set-Content -Path $stateFile -Value '{"lang":"ar"}' -Encoding utf8
Write-Host "STATE $stateFile lang=ar"

# --- launch -----------------------------------------------------------------
# A null audio output, so the playhead moves on a machine with no sound card,
# and a file the app watches to open its tray menu: the runner has no
# notification area to right-click.
$env:GX_MPV_AO = 'null'
$trayMenuSignal = Join-Path $music 'show-tray-menu'
$env:GX_TRAY_MENU_WATCH = $trayMenuSignal
Write-Host "EXE $Exe"
$app = Start-Process -FilePath $Exe -ArgumentList "`"$wav`"" -PassThru
$deadline = (Get-Date).AddSeconds(40)
$h = [IntPtr]::Zero
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 500
  $app.Refresh()
  if ($app.HasExited) { throw "the app exited before it drew a window (exit $($app.ExitCode))" }
  if ($app.MainWindowHandle -ne [IntPtr]::Zero) { $h = $app.MainWindowHandle; break }
}
if ($h -eq [IntPtr]::Zero) { throw 'no main window within 40s' }
Start-Sleep -Seconds $SettleSeconds

# --- the work area, and the window held inside it ---------------------------
$work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Write-Host "SCREEN bounds $($bounds.Width)x$($bounds.Height) work $($work.Width)x$($work.Height) at $($work.X),$($work.Y)"

$winW = [Math]::Min(1100, $work.Width - 20)
$winH = [Math]::Min(760, $work.Height - 20)
[GxWin]::SetWindowPos($h, [IntPtr]::Zero, ($work.X + 10), ($work.Y + 10), $winW, $winH, 0x0004) | Out-Null
Start-Sleep -Seconds 2
[GxWin]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 600

$rect = Get-ClientRectOnScreen $h
Write-Host "CLIENT $($rect.Left),$($rect.Top) $($rect.Right - $rect.Left)x$($rect.Bottom - $rect.Top)"
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Save-Screen (Join-Path $Shots '01_window.png') $screen.X $screen.Y $screen.Width $screen.Height
Save-Zoom (Join-Path $Shots '01_window.png') (Join-Path $Shots '01_bottom.png') $rect.Left ([Math]::Max(0, $rect.Bottom - 170)) ($rect.Right - $rect.Left) 170 2

# --- point 4: the window against the taskbar --------------------------------
$winRect = New-Object GxWin+RECT
[GxWin]::GetWindowRect($h, [ref]$winRect) | Out-Null
Write-Host "WINDOW rect $($winRect.Left),$($winRect.Top)..$($winRect.Right),$($winRect.Bottom); work $($work.Left),$($work.Top)..$($work.Right),$($work.Bottom)"
Assert-That ($winRect.Bottom -le $work.Bottom) 'the window ends at or above the bottom of the work area, so no row of it is behind the taskbar'
Assert-That ($winRect.Right -le $work.Right) 'the window ends at or inside the right edge of the work area'

# Maximised, the same question, which is the one that used to cover the taskbar.
[GxWin]::ShowWindow($h, 3) | Out-Null   # SW_MAXIMIZE
Start-Sleep -Seconds 2
[GxWin]::GetWindowRect($h, [ref]$winRect) | Out-Null
$zoomRect = Get-ClientRectOnScreen $h
Write-Host "MAXIMISED rect $($winRect.Left),$($winRect.Top)..$($winRect.Right),$($winRect.Bottom); client $($zoomRect.Left),$($zoomRect.Top)..$($zoomRect.Right),$($zoomRect.Bottom); work $($work.Left),$($work.Top)..$($work.Right),$($work.Bottom)"
# The question is what a person sees, and that is the client area: a frameless
# window still carries an invisible resize frame, so its window rect is 8px
# wider than the pixels it draws. The client area is what must stay clear of
# the taskbar.
Assert-That ($zoomRect.Bottom -le $work.Bottom + 1) 'a maximised window stops at the bottom of the work area'
Save-Screen (Join-Path $Shots '02_maximised.png') $screen.X $screen.Y $screen.Width $screen.Height
Save-Zoom (Join-Path $Shots '02_maximised.png') (Join-Path $Shots '02_maximised_bottom.png') $work.Left ([Math]::Max(0, $work.Bottom - 140)) $work.Width 140 2
[GxWin]::ShowWindow($h, 9) | Out-Null   # SW_RESTORE
Start-Sleep -Seconds 2
$rect = Get-ClientRectOnScreen $h

# The screenshot every landmark is measured in: the whole screen, because the
# window's own frame is drawn by the app and its client origin is not (0,0).
$shot = Join-Path $Shots '01_window.png'

# --- the header's own buttons, anchored on the red close button -------------
# The window's four controls sit at the trailing edge, 36 apart; the two menus
# and the quick add sit to their left. The red X is the one landmark in the row
# that cannot be mistaken for anything else.
function Find-CloseCentre([string]$path) {
  $img = [System.Drawing.Bitmap]::FromFile($path)
  $sumX = 0.0; $sumY = 0.0; $n = 0
  $limit = [Math]::Min(120, $img.Height)
  for ($y = 0; $y -lt $limit; $y++) {
    for ($x = 0; $x -lt $img.Width; $x++) {
      $c = $img.GetPixel($x, $y)
      if ($c.R -gt 170 -and $c.G -lt 120 -and $c.B -lt 120 -and ($c.R - $c.G) -gt 80) {
        $sumX += $x; $sumY += $y; $n++
      }
    }
  }
  $img.Dispose()
  if ($n -eq 0) { return $null }
  return [pscustomobject]@{ X = [int]($sumX / $n); Y = [int]($sumY / $n) }
}

$close = Find-CloseCentre $shot
$closeScreenX = 0
$closeScreenY = 0
$dashX = 0
$moreX = 0
$quickX = 0
if ($close -eq $null) {
  Write-Host 'SKIP no red close button in the header: the header points cannot be driven'
} else {
  $closeScreenX = $close.X
  $closeScreenY = $close.Y
  # The header is mirrored in Arabic - the close button sits at the near edge,
  # the rest of the frame and menu buttons run away from it - so the offsets
  # follow the language. The tools row and the transport do not mirror: only
  # the text and the list rows do.
  $dirSign = 1
  $dashX = $closeScreenX + $dirSign * 3 * 36
  $moreX = $dashX + $dirSign * 52
  $quickX = $moreX + $dirSign * 52
  Write-Host "HEADER close=$closeScreenX,$closeScreenY dash=$dashX more=$moreX quick=$quickX"
}


# --- the window in the language he reads ------------------------------------
# Seeded before launch, so this is the check that it took: Arabic text, and
# the list rows and their text running right to left.
Save-Screen (Join-Path $Shots '02a_window_arabic.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(700, $rect.Bottom - $rect.Top))
Save-Zoom (Join-Path $Shots '02a_window_arabic.png') (Join-Path $Shots '02b_bottom_arabic.png') 0 ([Math]::Max(0, ($rect.Bottom - $rect.Top) - 170)) ($rect.Right - $rect.Left) 170 2

# --- the tools row's A-B chip, found by its own border ----------------------
# The pills are drawn with a 1px border in the palette's border tone, which is
# the only mid-tone colour in the bottom bar. The A-B chip is the third one from
# the start of the row.
function Find-Pills([string]$path, [int]$bandTop, [int]$bandHeight) {
  $img = [System.Drawing.Bitmap]::FromFile($path)
  $cols = @{}
  for ($y = $bandTop; $y -lt [Math]::Min($bandTop + $bandHeight, $img.Height); $y++) {
    for ($x = 0; $x -lt $img.Width; $x++) {
      $c = $img.GetPixel($x, $y)
      $mid = ($c.R -gt 40 -and $c.R -lt 110 -and $c.B -gt 50 -and $c.B -lt 130 -and [Math]::Abs($c.R - 58) -lt 30 -and [Math]::Abs($c.G - 44) -lt 30 -and [Math]::Abs($c.B - 77) -lt 30)
      if ($mid) { $cols[$x] = $true }
    }
  }
  $img.Dispose()
  $xs = $cols.Keys | Sort-Object
  $groups = @()
  $start = $null; $last = $null
  foreach ($x in $xs) {
    if ($start -eq $null) { $start = $x; $last = $x; continue }
    if ($x - $last -le 3) { $last = $x; continue }
    $groups += ,@($start, $last)
    $start = $x; $last = $x
  }
  if ($start -ne $null) { $groups += ,@($start, $last) }
  return $groups
}

# The band above the transport, in screen coordinates.
$pills = Find-Pills $shot ($rect.Top + ($rect.Bottom - $rect.Top) - 130) 70
Write-Host "PILLS $($pills.Count): $(($pills | ForEach-Object { "$($_[0])..$($_[1])" }) -join ' ')"
if ($pills.Count -ge 3) {
  # A pill's border can be found in two runs (left edge, right edge) when the
  # fill between them is not the border tone, so the third pill runs to the
  # end of the next run when that run starts within the same chip.
  $abStart = $pills[2][0]
  $abEnd = $pills[2][1]
  if ($pills.Count -ge 4 -and ($pills[3][0] - $abEnd) -le 30) { $abEnd = $pills[3][1] }
  $abX = [int](($abStart + $abEnd) / 2)
  $abY = [int]($rect.Bottom - 130 + 35)
  # The row's own centre, from the pixels the chip is drawn in: a chip's tap
  # target is taller than its border, and a click below it lands on a neighbour.
  $img = [System.Drawing.Bitmap]::FromFile($shot)
  $ys = @()
  for ($yy = ($rect.Bottom - 130); $yy -lt [Math]::Min($rect.Bottom - 60, $img.Height); $yy++) {
    for ($xx = $abStart; $xx -le $abEnd; $xx++) {
      $c = $img.GetPixel($xx, $yy)
      if ([Math]::Abs($c.R - 58) -lt 30 -and [Math]::Abs($c.G - 44) -lt 30 -and [Math]::Abs($c.B - 77) -lt 30) { $ys += $yy; break }
    }
  }
  $img.Dispose()
  if ($ys.Count -gt 0) { $abY = [int](($ys[0] + $ys[$ys.Count - 1]) / 2) }
  Write-Host "AB chip at $abX,$abY (x $abStart..$abEnd)"

  Click-At $abX $abY
  Save-Screen (Join-Path $Shots '03_ab_a_set.png') $rect.Left ([Math]::Max(0, $rect.Bottom - 170)) ($rect.Right - $rect.Left) 170
  Save-Zoom (Join-Path $Shots '03_ab_a_set.png') (Join-Path $Shots '03_ab_a_set_zoom.png') 0 90 ($rect.Right - $rect.Left) 80 2

  Start-Sleep -Seconds 5
  Click-At $abX $abY
  Save-Screen (Join-Path $Shots '04_ab_looping.png') $rect.Left ([Math]::Max(0, $rect.Bottom - 170)) ($rect.Right - $rect.Left) 170
  Save-Zoom (Join-Path $Shots '04_ab_looping.png') (Join-Path $Shots '04_ab_looping_zoom.png') 0 90 ($rect.Right - $rect.Left) 80 2

  # The tooltip, on the same chip, while it is looping.
  Mouse-Move $abX $abY
  Start-Sleep -Seconds 2
  Save-Screen (Join-Path $Shots '05_ab_tooltip.png') $rect.Left ([Math]::Max(0, $rect.Bottom - 260)) ($rect.Right - $rect.Left) 260

  Click-At $abX $abY
  Save-Screen (Join-Path $Shots '06_ab_cleared.png') $rect.Left ([Math]::Max(0, $rect.Bottom - 170)) ($rect.Right - $rect.Left) 170
} else {
  Write-Host 'SKIP the tools row pills were not found'
}

# --- the transport, photographed on its own ---------------------------------
Save-Zoom $shot (Join-Path $Shots '07_transport.png') ($rect.Left + 60) ($rect.Bottom - 90) ([Math]::Min(900, $rect.Right - $rect.Left - 60)) 90 2

  # --- point 6: the quick add, and its two flows ---------------------------
  Click-At $quickX $closeScreenY
  Save-Screen (Join-Path $Shots '08_quick_add_menu.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(420, $rect.Bottom - $rect.Top))
  # Where the menu landed is in the picture. Asking the accessibility tree for
  # its rows was tried here and killed the app - a Flutter window that has its
  # semantics tree woken by an automation client is not worth the measurement,
  # and the anchor is held by test/quick_add_anchor_test.dart instead.
  # Escape closes a menu.
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Start-Sleep -Milliseconds 600

  foreach ($w in @(900, 620)) {
    [GxWin]::SetWindowPos($h, [IntPtr]::Zero, ($work.X + 10), ($work.Y + 10), $w, [Math]::Min(760, $work.Height - 20), 0x0004) | Out-Null
    Start-Sleep -Seconds 2
    $rect = Get-ClientRectOnScreen $h
    $small = Join-Path $Shots ("09_header_{0}.png" -f $w)
    Save-Screen $small $rect.Left $rect.Top ($rect.Right - $rect.Left) 90
    Save-Zoom $small (Join-Path $Shots ("09_header_{0}_zoom.png" -f $w)) 0 0 ($rect.Right - $rect.Left) 90 2
  }
  # Back to the window the other points were measured in.
  [GxWin]::SetWindowPos($h, [IntPtr]::Zero, ($work.X + 10), ($work.Y + 10), $winW, $winH, 0x0004) | Out-Null
  Start-Sleep -Seconds 2
  $rect = Get-ClientRectOnScreen $h

  # --- point 8: the sort menu, the bar, and the way back -------------------
  Click-At $moreX $closeScreenY
  Save-Screen (Join-Path $Shots '10_more_menu.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(560, $rect.Bottom - $rect.Top))
  Write-Host 'OPEN the three-dot menu was clicked; the shot shows where its rows landed'

  # --- point 5: the settings panel ----------------------------------------
  # The menu from the shot above is still open: clicking the button again would
  # close it, and the next click would land on the header.
  # The menu is drawn against the window's near edge, not under the button, and
  # its first row is Settings: 74px below the top of the client area.
  # The menu is drawn against the window's near edge, which is the right one in
  # Arabic, and its first row is Settings: 74px below the top of the client.
  Click-At ([int]($rect.Right - 90)) ([int]($rect.Top + 74))
  Save-Screen (Join-Path $Shots '11_settings_top.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(700, $rect.Bottom - $rect.Top))
  Wheel ([int]($rect.Left + ($rect.Right - $rect.Left) / 2)) ([int]($rect.Top + ($rect.Bottom - $rect.Top) / 2)) -6
  Save-Screen (Join-Path $Shots '12_settings_middle.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(700, $rect.Bottom - $rect.Top))
  Wheel ([int]($rect.Left + ($rect.Right - $rect.Left) / 2)) ([int]($rect.Top + ($rect.Bottom - $rect.Top) / 2)) -10
  Save-Screen (Join-Path $Shots '13_settings_bottom.png') $rect.Left $rect.Top ($rect.Right - $rect.Left) ([Math]::Min(700, $rect.Bottom - $rect.Top))
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Start-Sleep -Milliseconds 800

# --- point 7: the tray menu ------------------------------------------------
# Hide to the tray through the app's own button, then ask the shell for the
# icon and right-click it, which is the gesture the menu is for.
[GxWin]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 400
# The caption reads from the near edge: close, maximise, the tray arrow, the
# dash. The tray button is two steps from the close button, not one - one step
# is maximise, which is why the window never hid.
Click-At ($close.X + $dirSign * 2 * 36) $close.Y
Start-Sleep -Seconds 2
$hidden = -not [GxWin]::IsWindowVisible($h)
Write-Host "TRAY window hidden=$hidden"
if ($hidden) {
  try {
    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName UIAutomationTypes
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'GexoPlayer')
    $icon = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
    if ($icon -ne $null) {
      $r = $icon.Current.BoundingRectangle
      $ix = [int]($r.X + $r.Width / 2); $iy = [int]($r.Y + $r.Height / 2)
      Write-Host "TRAY icon at $ix,$iy"
      # A right click: the shell's own menu is not used, ours is.
      [GxWin]::SetCursorPos($ix, $iy) | Out-Null
      Start-Sleep -Milliseconds 150
      [GxWin]::mouse_event(0x0008, 0, 0, 0, [UIntPtr]::Zero)
      Start-Sleep -Milliseconds 80
      [GxWin]::mouse_event(0x0010, 0, 0, 0, [UIntPtr]::Zero)
      Start-Sleep -Seconds 1
      Save-Screen (Join-Path $Shots '14_tray_menu.png') $screen.X $screen.Y $screen.Width $screen.Height
    } else {
      Write-Host 'SKIP the tray icon was not found by name'
    }
  } catch {
    Write-Host "SKIP the tray icon could not be asked for: $($_.Exception.Message)"
  }
  [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
  Start-Sleep -Milliseconds 500
}

# --- point 7, second way in: the menu by its own code path ------------------
# The runner's notification area may hold no icon at all, and a menu nobody can
# right-click is still a menu that has to be looked at. The cursor goes where
# the icon would be - the far corner of the taskbar - and the app is asked to
# open the same menu the right click opens, so the shot shows the real thing.
[GxWin]::SetCursorPos(($work.Right - 30), ($work.Bottom - 8)) | Out-Null
Start-Sleep -Milliseconds 400
Set-Content -Path $trayMenuSignal -Value 'open' -Encoding ascii
Start-Sleep -Seconds 3
Save-Screen (Join-Path $Shots '14_tray_menu.png') $screen.X $screen.Y $screen.Width $screen.Height
Write-Host 'TRAYMENU the app was asked for its own menu at the taskbar corner'
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
Start-Sleep -Milliseconds 500

# --- what the app itself wrote ---------------------------------------------
$log = Get-ChildItem -Path $env:APPDATA -Recurse -Filter 'gexoplayer.log' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($log -ne $null) {
  Copy-Item $log.FullName (Join-Path $Shots 'gexoplayer.log') -Force
  Write-Host "LOG $($log.FullName)"
  Get-Content $log.FullName -Tail 60 | ForEach-Object { Write-Host "LOG  $_" }
}

# The runner's own account of the maximise messages, when it wrote one.
$trace = Join-Path $env:TEMP 'gx-clamp.log'
if (Test-Path $trace) {
  Copy-Item $trace (Join-Path $Shots 'gx-clamp.log') -Force
  Get-Content $trace | Select-Object -Last 30 | ForEach-Object { Write-Host "CLAMP $_" }
} else {
  Write-Host 'CLAMP no trace file'
}

if ($script:failures.Count -gt 0) {
  Write-Host "RESULT $($script:failures.Count) check(s) failed:"
  $script:failures | ForEach-Object { Write-Host "  - $_" }
  throw "$($script:failures.Count) checks failed"
}
Write-Host 'RESULT the points were driven' 
$app.CloseMainWindow() | Out-Null
Start-Sleep -Seconds 2
if (-not $app.HasExited) { $app.Kill() }
