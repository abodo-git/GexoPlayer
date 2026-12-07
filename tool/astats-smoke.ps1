# Load the swapped libmpv the way the app loads it, play a generated tone through
# astats, and read a level back out of the filter's metadata.
#
# This is the question the DLL decision turns on, and it is cheaper to answer on
# a runner than on his machine: if astats is compiled in and reachable, the
# property comes back with a number. If the DLL does not load, or the filter is
# absent, the property never appears and this fails - which is the same finding,
# for free, before a build reaches him.
param(
  [string]$BundleDir = 'build\windows\x64\runner\Release'
)
$ErrorActionPreference = 'Stop'

$dll = Get-ChildItem -Path $BundleDir -Recurse -Filter 'libmpv-2.dll' | Select-Object -First 1
if (-not $dll) { throw "no libmpv-2.dll under $BundleDir" }
Write-Host "dll under test: $($dll.FullName) $($dll.Length) bytes"

# A tone, written by hand so the test needs no encoder on the runner.
$wav = Join-Path $env:RUNNER_TEMP 'tone.wav'
$rate = 44100; $secs = 3; $freq = 440.0
$samples = $rate * $secs
$fs = [System.IO.File]::Create($wav)
$bw = New-Object System.IO.BinaryWriter($fs)
$dataBytes = $samples * 2
$bw.Write([char[]]'RIFF'); $bw.Write([int](36 + $dataBytes)); $bw.Write([char[]]'WAVE')
$bw.Write([char[]]'fmt '); $bw.Write([int]16); $bw.Write([int16]1); $bw.Write([int16]1)
$bw.Write([int]$rate); $bw.Write([int]($rate * 2)); $bw.Write([int16]2); $bw.Write([int16]16)
$bw.Write([char[]]'data'); $bw.Write([int]$dataBytes)
for ($i = 0; $i -lt $samples; $i++) {
  $v = [int16](16000 * [Math]::Sin(2 * [Math]::PI * $freq * $i / $rate))
  $bw.Write($v)
}
$bw.Close(); $fs.Close()
Write-Host "tone: $wav $((Get-Item $wav).Length) bytes"

$src = @"
using System;
using System.Runtime.InteropServices;
public static class Mpv {
  const string D = @"$($dll.FullName)";
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern IntPtr mpv_create();
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_set_option_string(IntPtr c, string n, string v);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_set_property_string(IntPtr c, string n, string v);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_initialize(IntPtr c);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_command(IntPtr c, IntPtr[] a);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_get_property(IntPtr c, string n, int format, ref double data);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern void mpv_free(IntPtr p);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern IntPtr mpv_wait_event(IntPtr c, double t);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern IntPtr mpv_error_string(int code);
  [DllImport(D, CallingConvention = CallingConvention.Cdecl)] public static extern int mpv_terminate_destroy(IntPtr c);
}
"@
Add-Type -TypeDefinition $src

$ctx = [Mpv]::mpv_create()
if ($ctx -eq [IntPtr]::Zero) { throw 'mpv_create returned null - the dll did not load' }
Write-Host 'mpv_create: ok'

foreach ($pair in @(
    @('vo', 'null'),
    @('ao', 'null'),
    @('audio-display', 'no'),
    @('af', 'astats=metadata=1:reset=1'),
    @('terminal', 'no'),
    @('msg-level', 'all=error'),
    @('config', 'no')
  )) {
  $rc = [Mpv]::mpv_set_option_string($ctx, $pair[0], $pair[1])
  if ($rc -lt 0) { throw "set_option $($pair[0])=$($pair[1]) failed: $rc" }
}
$rc = [Mpv]::mpv_initialize($ctx)
if ($rc -lt 0) { throw "mpv_initialize failed: $rc" }
Write-Host 'mpv_initialize: ok'

# mpv_command takes a NULL-terminated array of strings. Without the terminator
# mpv walks past the end of the array into whatever follows it in the heap, and
# the damage surfaces at the next call - which is how the first run died with an
# access violation inside mpv_get_property_string right after a "successful"
# loadfile. The terminator is the fix; the free afterwards is housekeeping.
function New-Argv([string[]]$items) {
  $arr = New-Object IntPtr[] ($items.Length + 1)
  for ($i = 0; $i -lt $items.Length; $i++) {
    $arr[$i] = [System.Runtime.InteropServices.Marshal]::StringToHGlobalAnsi($items[$i])
  }
  $arr[$items.Length] = [IntPtr]::Zero
  return $arr
}
function Free-Argv([IntPtr[]]$arr) {
  foreach ($h in $arr) {
    if ($h -ne [IntPtr]::Zero) { [System.Runtime.InteropServices.Marshal]::FreeHGlobal($h) }
  }
}
$argv = New-Argv @('loadfile', $wav)
try {
  $rc = [Mpv]::mpv_command($ctx, $argv)
} finally {
  Free-Argv $argv
}
if ($rc -lt 0) { throw "loadfile failed: $rc" }
Write-Host 'loadfile: ok'

# The key carries the filter's own prefix: mpv strips only "lavfi." and keeps
# "astats.", so the path is af-metadata/<label>/lavfi.astats.<key>. Verified
# against a real astats chain: the first two forms below return (error) and the
# third returns a number, which is why this is written down here.
$names = @(
  'af-metadata/astats/lavfi.astats.Overall.RMS_level',
  'af-metadata/astats/lavfi.astats.Overall.Peak_level'
)
$found = @{}
$deadline = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $deadline) {
  [void][Mpv]::mpv_wait_event($ctx, 0.25)
  foreach ($n in $names) {
    if ($found.ContainsKey($n)) { continue }
    # MPV_FORMAT_DOUBLE is 5. The value is asked for as a number, so no string
    # comes back across the boundary: the string form died with an access
    # violation before it returned anything, twice, on two different runners.
    $d = 0.0
    $rc = [Mpv]::mpv_get_property($ctx, $n, 5, [ref]$d)
    if ($rc -ge 0) {
      $found[$n] = $d.ToString([System.Globalization.CultureInfo]::InvariantCulture)
      Write-Host "$n = $d"
    }
  }
  if ($found.Count -eq $names.Count) { break }
}
[void][Mpv]::mpv_terminate_destroy($ctx)

if ($found.Count -eq 0) {
  throw 'astats produced no level metadata: the filter is not live in this dll'
}
$numeric = 0
foreach ($k in $found.Keys) {
  $d = 0.0
  if ([double]::TryParse($found[$k], [ref]$d)) { $numeric++ }
}
if ($numeric -eq 0) { throw "levels came back but none parse as a number: $($found | Out-String)" }
# A number is not enough: a meter reading silence is a dead meter with a pulse.
# The tone is written at 16000 of 32768, so RMS should land near -9 dBFS; the
# band below only rejects silence and clipping, and the exact value is printed
# for whoever tunes the meter.
$rms = 0.0
if ([double]::TryParse($found['af-metadata/astats/lavfi.astats.Overall.RMS_level'], [ref]$rms)) {
  if ($rms -lt -60 -or $rms -gt 0) { throw "astats RMS is $rms dBFS for a tone at half scale - the level is not tracking the audio" }
  Write-Host "astats RMS on a half-scale 440 Hz tone: $rms dBFS"
}
Write-Host "astats live: $numeric of $($found.Count) level properties returned numbers"
