<#
  The window's four controls, driven on a real Windows window, with pictures.

  Why this exists: "the tray button hides the window and it comes back", "the
  square maximises and restores" and "the dash is a different button" are
  Win32 facts about a Win32 window. A widget test can prove which glyph is
  drawn and which method a tap calls; it cannot prove that the window the OS
  holds went iconic, went invisible, and came back. That is what this does, and
  it takes a screenshot of the top bar in both states on the way, because the
  one question a picture answers and a log does not is which icon is which.

  How the buttons are found: the close button is the only red thing in the top
  strip (0xE5484D, drawn red in both states), so its centroid in the first
  screenshot gives the exact position of the whole cluster. The four buttons
  are 32px wide with 2px of padding each side, laid out at the trailing edge,
  so each one is 36px from the next. Nothing here is a coordinate typed in by
  hand that could drift when the row changes.

  What each click asserts:
    dash    the window is iconic (IsIconic) - down in the taskbar
    tray    the window is not visible (IsWindowVisible false) and the process
            is alive - off the taskbar, in the tray
    square  the window placement says SW_SHOWMAXIMIZED, and the second click
            puts it back at SW_SHOWNORMAL
  Restoring from the tray is a second launch of the exe, which is the path the
  app's own single-instance handler owns and the one tool/win/verify-second-
  launch.ps1 already measures.
#>
param(
  [Parameter(Mandatory = $true)][string]$Exe,
  [Parameter(Mandatory = $true)][string]$Shots,
  [int]$SettleSeconds = 10
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class GxWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct WINDOWPLACEMENT {
    public int length; public int flags; public int showCmd;
    public POINT minPosition; public POINT maxPosition; public RECT normalPosition;
  }
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr h, ref WINDOWPLACEMENT p);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr extra);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern IntPtr SetActiveWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT {
    public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo;
  }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT {
    public uint type; public MOUSEINPUT mi;
  }
  [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
}
"@

New-Item -ItemType Directory -Force -Path $Shots | Out-Null

function Get-WindowRect([IntPtr]$h) {
  $r = New-Object GxWin+RECT
  if (-not [GxWin]::GetWindowRect($h, [ref]$r)) { throw 'GetWindowRect failed' }
  return $r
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

function Get-Placement([IntPtr]$h) {
  $p = New-Object GxWin+WINDOWPLACEMENT
  $p.length = [System.Runtime.InteropServices.Marshal]::SizeOf($p)
  if (-not [GxWin]::GetWindowPlacement($h, [ref]$p)) { throw 'GetWindowPlacement failed' }
  return $p
}

function Save-Screen([string]$path, [int]$x, [int]$y, [int]$w, [int]$h) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h))
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host "SHOT $path ($w x $h at $x,$y)"
}

# The same region, drawn three times as large, so a 16px glyph can be read in
# the report rather than guessed at.
function Save-Zoom([string]$from, [string]$to, [int]$x, [int]$y, [int]$w, [int]$h, [int]$scale = 3) {
  $src = [System.Drawing.Image]::FromFile($from)
  $bmp = New-Object System.Drawing.Bitmap ($w * $scale), ($h * $scale)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
  $g.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, ($w * $scale), ($h * $scale)), (New-Object System.Drawing.Rectangle $x, $y, $w, $h), [System.Drawing.GraphicsUnit]::Pixel)
  $g.Dispose()
  $src.Dispose()
  $bmp.Save($to, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host "ZOOM $to"
}

# The close button's centre, found in a screenshot: the reddest cluster in the
# top strip. The whole cluster's geometry follows from it.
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
  if ($n -eq 0) { throw "no red pixel in the top strip of ${path}: the close button was not found" }
  return [pscustomobject]@{ X = [int]($sumX / $n); Y = [int]($sumY / $n); Pixels = $n }
}

# A left click at a screen point, through SendInput with absolute coordinates.
#
# The first version used SetCursorPos + mouse_event and the window did not take
# the click. An absolute SendInput carries its own coordinates, so there is no
# cursor position to lose and no second call to race with the first.
function Click-At([int]$x, [int]$y) {
  $screenW = [GxWin]::GetSystemMetrics(0)
  $screenH = [GxWin]::GetSystemMetrics(1)
  $absX = [int]([Math]::Round($x * 65535.0 / ($screenW - 1)))
  $absY = [int]([Math]::Round($y * 65535.0 / ($screenH - 1)))
  $size = [System.Runtime.InteropServices.Marshal]::SizeOf([type][GxWin+INPUT])
  $sent = 0
  foreach ($flags in @(0x8001, 0x8002, 0x8004)) {   # move, left down, left up
    $mi = New-Object GxWin+MOUSEINPUT
    $mi.dx = $absX
    $mi.dy = $absY
    $mi.mouseData = 0
    $mi.dwFlags = $flags
    $mi.time = 0
    $mi.dwExtraInfo = [IntPtr]::Zero
    $one = New-Object GxWin+INPUT
    $one.type = 0
    $one.mi = $mi
    $sent += [GxWin]::SendInput(1, @($one), $size)
    Start-Sleep -Milliseconds 90
  }
  if ($sent -ne 3) {
    # SendInput refused (it does when the session will not take synthetic
    # input). The older pair is the fallback, and it is worth saying which one
    # ran, because they fail in different ways.
    Write-Host "CLICK SendInput sent $sent of 3, falling back to the cursor pair at $x,$y"
    [GxWin]::SetCursorPos($x, $y) | Out-Null
    Start-Sleep -Milliseconds 120
    [GxWin]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [GxWin]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  }
  Start-Sleep -Milliseconds 600
}

# Bring the window forward by clicking the empty middle of the header, which
# presses no control: the first click of a run can land on a window that is not
# in front, and a window that is not in front is a click the app never hears.
function Activate-Window([IntPtr]$h, [int]$x, [int]$y) {
  [GxWin]::BringWindowToTop($h) | Out-Null
  [GxWin]::SetActiveWindow($h) | Out-Null
  [GxWin]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 400
  Click-At $x $y
  Start-Sleep -Milliseconds 400
  Write-Host "FOREGROUND $([GxWin]::GetForegroundWindow()) (window $h)"
}

function Assert-That([bool]$condition, [string]$what) {
  if ($condition) {
    Write-Host "PASS $what"
  } else {
    Write-Host "FAIL $what"
    throw $what
  }
}

# --- launch -----------------------------------------------------------------
Write-Host "EXE $Exe"
$app = Start-Process -FilePath $Exe -PassThru
$deadline = (Get-Date).AddSeconds(40)
$h = [IntPtr]::Zero
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Milliseconds 500
  $app.Refresh()
  if ($app.HasExited) { throw "the app exited before it drew a window (exit $($app.ExitCode))" }
  if ($app.MainWindowHandle -ne [IntPtr]::Zero) { $h = $app.MainWindowHandle; break }
}
if ($h -eq [IntPtr]::Zero) { throw 'no main window within 40s' }
Write-Host "WINDOW handle=$h"

# The window exists before the first frame is drawn, so the settle is what
# makes the next measurement a measurement of the app rather than of startup.
Start-Sleep -Seconds $SettleSeconds

# A known size and position, inside the screen: the geometry below is derived
# from the window, and a window that opens at whatever the last size was would
# put the buttons somewhere else than the screenshot says. It is also held to
# the work area, because the first run of this driver asked for 1200x800 on a
# 1024x768 runner: the window took it, the two trailing buttons went off the
# screen with it, and the picture showed a bar with two buttons and no red X to
# find. The window has to fit for the row to be photographable.
$work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Write-Host "SCREEN work area $($work.Width)x$($work.Height) at $($work.X),$($work.Y)"
$winW = [Math]::Min(1200, $work.Width - 20)
$winH = [Math]::Min(800, $work.Height - 20)
[GxWin]::SetWindowPos($h, [IntPtr]::Zero, ($work.X + 10), ($work.Y + 10), $winW, $winH, 0x0004) | Out-Null
Start-Sleep -Seconds 2
[GxWin]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 800

$rect = Get-ClientRectOnScreen $h
$w = $rect.Right - $rect.Left
$hgt = $rect.Bottom - $rect.Top
Write-Host "CLIENT $($rect.Left),$($rect.Top) ${w}x${hgt}"

$normalShot = Join-Path $Shots 'window_normal.png'
Save-Screen $normalShot $rect.Left $rect.Top $w $hgt
Save-Zoom $normalShot (Join-Path $Shots 'window_normal_bar.png') ([Math]::Max(0, $w - 260)) 0 260 ([Math]::Min(80, $hgt)) 3

$close = Find-CloseCentre $normalShot
Write-Host "CLOSE centre $($close.X),$($close.Y) from $($close.Pixels) red pixels"

# 32px buttons with 2px padding each side, laid out at the trailing edge.
#
# The centroid came from the screenshot, so it is measured in the client area;
# the clicks go to the screen. The two are not the same origin - the client
# area starts where the window's frame put it - and the run that clicked at the
# client coordinate while the window sat 18 pixels right of the screen's edge
# pressed nothing at all.
$step = 36
$y = $close.Y
$closeX = $close.X
$squareX = $closeX - $step
$trayX = $closeX - 2 * $step
$dashX = $closeX - 3 * $step
$toScreenX = $rect.Left
$toScreenY = $rect.Top
Write-Host "BUTTONS client dash=$dashX tray=$trayX square=$squareX close=$closeX at y=$y, client origin $toScreenX,$toScreenY"

# What a screen reader sees, printed rather than asserted: Flutter's own UIA
# tree is the evidence for the labels, and a name that is missing here is worth
# knowing about even though the click below still works.
try {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  Start-Sleep -Seconds 1
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $names = @()
  foreach ($e in $all) {
    $n = $e.Current.Name
    if ($n) { $names += $n }
  }
  Write-Host "UIA count $($names.Count): $((($names | Select-Object -First 40) -join ' | '))"
} catch {
  Write-Host "UIA names: could not be read: $($_.Exception.Message)"
}

# --- the square -------------------------------------------------------------
Activate-Window $h ([int]($toScreenX + $w / 2)) ([int]($toScreenY + $y))
Click-At ([int]($toScreenX + $squareX)) ([int]($toScreenY + $y))
$p = Get-Placement $h
if ($p.showCmd -ne 3) {
  # One more press, far enough after the first not to read as a double click:
  # the first press may have been the one that brought the window forward.
  Write-Host "RETRY the square did not maximise on the first press (showCmd=$($p.showCmd))"
  Click-At ([int]($toScreenX + $squareX)) ([int]($toScreenY + $y))
  $p = Get-Placement $h
}
Assert-That ($p.showCmd -eq 3) "the square maximises the window (showCmd=$($p.showCmd), 3 is SW_SHOWMAXIMIZED)"

# A maximised window's rect is the screen plus the invisible resize borders,
# which can sit at a negative coordinate: the screen is what is actually there
# to photograph, so the screen is what this takes. It also makes the picture's
# pixels screen coordinates, which is what the restore press needs: maximising
# moves the window, so the geometry measured before it no longer points at the
# same buttons. That is what the run before this one proved - the square
# maximised, and the second press landed 14 pixels left of it and did nothing.
$maxRect = Get-WindowRect $h
Write-Host "MAXIMISED rect $($maxRect.Left),$($maxRect.Top) x $($maxRect.Right - $maxRect.Left) y $($maxRect.Bottom - $maxRect.Top)"
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$maxShot = Join-Path $Shots 'window_maximised.png'
Save-Screen $maxShot $screen.X $screen.Y $screen.Width $screen.Height
Save-Zoom $maxShot (Join-Path $Shots 'window_maximised_bar.png') ([Math]::Max(0, $screen.Width - 260)) 0 260 80 3

$maxClose = Find-CloseCentre $maxShot
Write-Host "MAXIMISED close centre $($maxClose.X),$($maxClose.Y)"
Click-At ([int]($maxClose.X - $step)) ([int]$maxClose.Y)
$p = Get-Placement $h
if ($p.showCmd -ne 1) {
  Write-Host "RETRY the square did not restore on the first press (showCmd=$($p.showCmd))"
  Click-At ([int]($maxClose.X - $step)) ([int]$maxClose.Y)
  $p = Get-Placement $h
}
Assert-That ($p.showCmd -eq 1) "the square restores the window (showCmd=$($p.showCmd), 1 is SW_SHOWNORMAL)"

# Back to the normal shape: the geometry the dash and the tray button are
# pressed at is the one measured before the maximise, but the window may have
# been put back a pixel or two elsewhere, so the client origin is read again.
$back = Get-ClientRectOnScreen $h
$toScreenX = $back.Left
$toScreenY = $back.Top
Write-Host "RESTORED client $($back.Left),$($back.Top)"

# --- the dash ---------------------------------------------------------------
Click-At ([int]($toScreenX + $dashX)) ([int]($toScreenY + $y))
Start-Sleep -Seconds 1
Assert-That ([GxWin]::IsIconic($h)) 'the dash puts the window down in the taskbar (IsIconic)'
Assert-That ([GxWin]::IsWindowVisible($h)) 'the dash leaves the window visible, not hidden'
[GxWin]::ShowWindow($h, 9) | Out-Null   # SW_RESTORE
Start-Sleep -Seconds 1
Assert-That (-not [GxWin]::IsIconic($h)) 'the taskbar brings it back up'

# --- the tray button --------------------------------------------------------
[GxWin]::SetForegroundWindow($h) | Out-Null
Start-Sleep -Milliseconds 500
Click-At ([int]($toScreenX + $trayX)) ([int]($toScreenY + $y))
Start-Sleep -Seconds 1
Assert-That (-not [GxWin]::IsWindowVisible($h)) 'the tray button hides the window (IsWindowVisible false)'
Assert-That (-not $app.HasExited) 'the app is still running while it is in the tray'

# Back from the tray: the app is already running, so a second launch is the
# person asking for it again - the path the single-instance handler owns.
$second = Start-Process -FilePath $Exe -PassThru
$second.WaitForExit(20000) | Out-Null
Write-Host "SECOND launch exit=$($second.ExitCode)"
Start-Sleep -Seconds 2
$app.Refresh()
Assert-That ([GxWin]::IsWindowVisible($h)) 'a second launch brings the window back from the tray'
Assert-That (-not [GxWin]::IsIconic($h)) 'and it comes back up, not down in the taskbar'

Write-Host 'RESULT the four controls were driven on a real window'
$app.CloseMainWindow() | Out-Null
Start-Sleep -Seconds 2
if (-not $app.HasExited) { $app.Kill() }
