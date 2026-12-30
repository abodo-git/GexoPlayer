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

function Assert-That([bool]$condition, [string]$what) {
  if ($condition) { Write-Host "PASS $what" }
  else { Write-Host "FAIL $what"; throw $what }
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

# --- launch -----------------------------------------------------------------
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

# The bottom of the window, which is where the transport lives, photographed
# with the taskbar in it: the point is that the app's own rows are above the
# taskbar and not behind it.
$barTop = [Math]::Max(0, $rect.Bottom - 160)
Save-Screen (Join-Path $Shots '02_bottom.png') $rect.Left $barTop ($rect.Right - $rect.Left) ([Math]::Min($screen.Height - $barTop, 200))
Write-Host "BOTTOM of the window is at $($rect.Bottom); the screen ends at $($screen.Height)"

Write-Host 'RESULT the app launched and was photographed'
$app.CloseMainWindow() | Out-Null
Start-Sleep -Seconds 2
if (-not $app.HasExited) { $app.Kill() }
