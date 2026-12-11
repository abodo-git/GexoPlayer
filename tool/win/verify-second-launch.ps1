<#
  A second launch of GexoPlayer, on a real Windows desktop.

  What it drives, in the order a person does it:

    1. start the player, and wait for its window;
    2. minimise it (the taskbar case) or start it with --start-hidden (the tray
       case he actually reported);
    3. start it again, the way a shortcut or the Start menu does;
    4. read the result from user32 rather than from the app's own word: the
       second process has to be gone, and the first window has to be visible,
       restored, and in front.

  Nothing here is a proxy for the real thing. The window handle is found the way
  the runner finds it - the Flutter window class and the app's title - and every
  assertion is a call into user32.

  Usage: pwsh -File tool/win/verify-second-launch.ps1 -Exe <path to gexoplayer.exe>
#>
param(
  [Parameter(Mandatory = $true)][string]$Exe
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path $Exe)) {
  throw "no exe at $Exe - the build did not produce one, so nothing was verified"
}

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class GxWin {
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  public static extern IntPtr FindWindowW(string lpClassName, string lpWindowName);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
"@

$WindowClass = 'FLUTTER_RUNNER_WIN32_WINDOW'
# Long enough for the first frame and the app's own startup to be over, so the
# state the case puts the window in is the state the second launch acts on.
$SettleSeconds = 10
$WindowTitle = 'GexoPlayer'
$WM_SYSCOMMAND = 0x0112
$SC_MINIMIZE = 0xF020

$started = @()

function Find-GxWindow {
  return [GxWin]::FindWindowW($WindowClass, $WindowTitle)
}

function Wait-GxWindow([int]$Seconds) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  do {
    $h = Find-GxWindow
    if ($h -ne [IntPtr]::Zero) { return $h }
    Start-Sleep -Milliseconds 250
  } while ((Get-Date) -lt $deadline)
  return [IntPtr]::Zero
}

function Wait-Condition([scriptblock]$Condition, [int]$Seconds, [string]$What) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  do {
    if (& $Condition) { return $true }
    Start-Sleep -Milliseconds 250
  } while ((Get-Date) -lt $deadline)
  Write-Host "FAIL: $What (waited $Seconds s)"
  return $false
}

function Stop-AllStarted {
  foreach ($p in $started) {
    try {
      if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force }
    } catch {
      # Nothing to report: a process that has already gone is the outcome here.
    }
  }
}

function Write-WindowState([string]$Case, [IntPtr]$Hwnd, $Process) {
  $visible = [GxWin]::IsWindowVisible($Hwnd)
  $iconic = [GxWin]::IsIconic($Hwnd)
  $alive = $false
  if ($Process) { $alive = -not $Process.HasExited }
  Write-Host "${Case}: window $Hwnd visible=$visible iconic=$iconic appAlive=$alive"
}

function Start-Player([string[]]$ExtraArgs) {
  # An empty argument list is not the same call as no argument list at all.
  if ($ExtraArgs -and $ExtraArgs.Count -gt 0) {
    $p = Start-Process -FilePath $Exe -ArgumentList $ExtraArgs -PassThru
  } else {
    $p = Start-Process -FilePath $Exe -PassThru
  }
  $script:started += $p
  return $p
}

# The next case must not find the previous case's window and call it its own.
function Wait-NoWindow([int]$Seconds) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  do {
    if ((Find-GxWindow) -eq [IntPtr]::Zero) { return }
    Start-Sleep -Milliseconds 250
  } while ((Get-Date) -lt $deadline)
  throw 'the previous window was still there when the next case started'
}

# One launch, the state it is put in, and what a second launch has to do about
# it. Returns nothing; throws on the first thing that is not true.
function Test-SecondLaunch {
  param(
    [string]$Case,
    [string[]]$FirstArgs,
    [scriptblock]$PutItAway,
    [scriptblock]$ItIsAway
  )

  Write-Host "--- $Case"

  $first = Start-Player $FirstArgs
  $hwnd = Wait-GxWindow 90
  if ($hwnd -eq [IntPtr]::Zero) {
    throw "${Case}: no window appeared within 90 s, so the launch was never in a state to be tested"
  }
  Write-Host "${Case}: first launch pid $($first.Id), window $hwnd"

  # Let the app finish starting before anything is concluded from its window.
  #
  # This is the plant's finding, and it was a real hole: the window exists
  # before the first frame is drawn, so a driver that fires the second launch
  # the moment FindWindow answers cannot tell "the app showed itself" from "the
  # fix showed it". On the old code the tray case passed that way - the window
  # appeared a second later, on its own, and the second launch got the credit.
  Write-Host "${Case}: settling for $SettleSeconds s before anything is measured"
  Start-Sleep -Seconds $SettleSeconds
  # What the window actually is at this point, printed rather than assumed: a
  # failure that says only "not in the state" leaves the next reader guessing
  # between a window that never hid and an app that exited.
  Write-WindowState $Case $hwnd $first

  & $PutItAway
  if (-not (Wait-Condition $ItIsAway 15 "${Case}: the window never reached the state being tested")) {
    Write-WindowState $Case $hwnd $first
    throw "${Case}: the window did not get into the state the case is about"
  }
  # And it has to still be in that state a moment later, so that whatever
  # changes it afterwards is the second launch and not the app still arriving.
  Start-Sleep -Seconds 3
  if (-not (& $ItIsAway)) {
    throw "${Case}: the window left the state being tested on its own, so a second launch could not be what brings it back"
  }

  $second = Start-Player @()
  if (-not $second.WaitForExit(20000)) {
    throw "${Case}: the second launch is still running after 20 s - that is a second instance, which is the thing that must never happen"
  }
  Write-Host "${Case}: second launch pid $($second.Id) exited with $($second.ExitCode)"

  if (-not (Wait-Condition { [GxWin]::IsWindowVisible($hwnd) } 15 "${Case}: the window did not come back on screen")) {
    throw "${Case}: the window is still not visible - the second launch did nothing, which is the defect"
  }
  if (-not (Wait-Condition { -not [GxWin]::IsIconic($hwnd) } 15 "${Case}: the window is still minimised")) {
    throw "${Case}: the window is visible but still minimised"
  }

  $foreground = [GxWin]::GetForegroundWindow()
  if ($foreground -ne $hwnd) {
    throw "${Case}: the window is on screen but not in front - foreground is $foreground, the player's window is $hwnd"
  }
  Write-Host "${Case}: PASS - window visible, restored, and in front"
  if ($Case -eq 'minimised') {
    # Said out loud so the next reader does not take this line as proof of the
    # fix: the old code handled an iconic window too, so this case passes with
    # or without the change. The tray case is the one that discriminates.
    Write-Host "${Case}: this case passes on the old code as well - the tray case is the discriminating one"
  }

  Stop-AllStarted
  $script:started = @()
  Wait-NoWindow 20
  Start-Sleep -Seconds 1
}

try {
  # The case from the report: open while it is sitting in the tray, hidden.
  Test-SecondLaunch `
    -Case 'tray' `
    -FirstArgs @('--start-hidden') `
    -PutItAway {
      # Already hidden: nothing to do, and the check below is what proves it.
    } `
    -ItIsAway {
      $h = Find-GxWindow
      return ($h -ne [IntPtr]::Zero) -and (-not [GxWin]::IsWindowVisible($h))
    }

  # The same thing from the taskbar, where the window is minimised rather than
  # hidden - a different state to Windows, and the one the old code half-handled.
  Test-SecondLaunch `
    -Case 'minimised' `
    -FirstArgs @() `
    -PutItAway {
      $h = Find-GxWindow
      [void][GxWin]::SendMessage($h, $WM_SYSCOMMAND, [IntPtr]$SC_MINIMIZE, [IntPtr]::Zero)
    } `
    -ItIsAway {
      $h = Find-GxWindow
      return ($h -ne [IntPtr]::Zero) -and [GxWin]::IsIconic($h)
    }

  Write-Host 'VERDICT: both launches behaved - the second process exited, and the window came back visible, restored and in front in both the tray and minimised cases'
  exit 0
} catch {
  Write-Host "VERDICT: $($_.Exception.Message)"
  exit 1
} finally {
  Stop-AllStarted
}
