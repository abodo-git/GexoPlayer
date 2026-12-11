<#
  How long the X takes, on a real Windows desktop.

  He reported it: pressing the close button takes a long time to close
  GexoPlayer on Windows 10, always, with playback stopped as well. Nothing about
  that can be timed from a Linux machine - the click is a WM_CLOSE, the number
  he feels is the time until the process is gone, and the parts that can hold it
  are Windows ones.

  So: start the app, wait for its window, send the same WM_CLOSE the X sends,
  and time until the process actually exits. Then read the app's own log for the
  QUIT line, which breaks the in-process part into its phases - so a slow exit
  says which half it is slow in and which phase inside it.

  The budget: 700 ms from the click to the process being gone. It was 1500 when
  the close was broken - a number chosen to describe the defect, not the app.
  With the cause fixed the same measurement reads 139 ms with the audio device
  and 57 ms without it, so 700 is five times the worst of those: enough headroom
  for a slower runner or a colder disk, and still under the point where a person
  wonders whether the click registered.

  Usage: pwsh -File tool/win/verify-close-time.ps1 -Exe <path to gexoplayer.exe>
#>
param(
  [Parameter(Mandatory = $true)][string]$Exe,
  [int]$MaxMs = 700,
  # Extra arguments for the app. --no-audio is the experiment that separates the
  # audio subsystem from the window teardown: same window, same close, no device.
  [string[]]$AppArgs = @(),
  [string]$Label = 'audio'
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Exe)) {
  throw "no exe at $Exe - nothing was measured"
}

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class GxClose {
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  public static extern IntPtr FindWindowW(string lpClassName, string lpWindowName);
  [DllImport("user32.dll")] public static extern IntPtr PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@

$WindowClass = 'FLUTTER_RUNNER_WIN32_WINDOW'
$WindowTitle = 'GexoPlayer'
$WM_CLOSE = 0x0010

function Find-GxWindow {
  return [GxClose]::FindWindowW($WindowClass, $WindowTitle)
}

if ($AppArgs -and $AppArgs.Count -gt 0) {
  $app = Start-Process -FilePath $Exe -ArgumentList $AppArgs -PassThru
} else {
  $app = Start-Process -FilePath $Exe -PassThru
}
try {
  $deadline = (Get-Date).AddSeconds(90)
  $hwnd = [IntPtr]::Zero
  while ($hwnd -eq [IntPtr]::Zero -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 250
    $hwnd = Find-GxWindow
  }
  if ($hwnd -eq [IntPtr]::Zero) {
    throw 'no window appeared within 90 s, so there was nothing to close'
  }
  # Let the app finish starting: a close fired inside its own startup measures
  # startup, not the close.
  Start-Sleep -Seconds 10

  $watch = [System.Diagnostics.Stopwatch]::StartNew()
  [void][GxClose]::PostMessage($hwnd, $WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
  $exited = $app.WaitForExit(30000)
  $watch.Stop()
  $ms = $watch.ElapsedMilliseconds

  if (-not $exited) {
    throw "the process was still running 30 s after the close - it did not exit at all"
  }
  Write-Host "CLOSE [$Label]: $ms ms from WM_CLOSE to the process being gone"

  # The app's own breakdown, if it got written before the process went.
  $logs = Get-ChildItem -Path $env:APPDATA -Filter 'gexoplayer.log' -Recurse -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending
  if ($logs) {
    $quit = Select-String -Path $logs[0].FullName -Pattern '^QUIT ' | Select-Object -Last 1
    if ($quit) {
      Write-Host "CLOSE log: $($quit.Line)"
    } else {
      Write-Host "CLOSE log: no QUIT line in $($logs[0].FullName)"
    }
    # The whole tail, because the absence of a line is evidence too: a run where
    # the close never reached the app shows it by what is not in these lines.
    Write-Host "CLOSE log tail of $($logs[0].FullName):"
    Get-Content $logs[0].FullName -Tail 12 | ForEach-Object { Write-Host "CLOSE tail: $_" }
  } else {
    Write-Host 'CLOSE log: no gexoplayer.log found under APPDATA'
  }

  if ($ms -gt $MaxMs) {
    throw "the close took $ms ms [$Label], over the $MaxMs ms budget"
  }
  Write-Host "CLOSE [$Label]: PASS - inside the $MaxMs ms budget"
  exit 0
} catch {
  Write-Host "CLOSE: FAIL - $($_.Exception.Message)"
  exit 1
} finally {
  try { if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force } } catch { }
}
