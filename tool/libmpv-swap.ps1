# Replace the shipped Windows libmpv with the full build that carries libavfilter.
#
# Why a swap and not a different package: media_kit's own Windows build is
# minimal on purpose (11 audio filters, no astats), and the analyser needs
# astats and a spectrum source. The build below is from the same day as ours
# (2023-09-24) so the libavformat/libavcodec major stays 60, and it exports the
# same client API version (2.1), which is what media_kit's bindings bind to.
#
# Pinned by md5, because a URL that returns a different file next month is a
# build that changes without a commit. If the download does not hash to the
# value recorded here, this fails instead of shipping something else.
param(
  [string]$BundleDir = 'build\windows\x64\runner\Release',
  [string]$Archive   = 'mpv-dev-x86_64-20230924-git-140d018.7z',
  [string]$Url       = 'https://sourceforge.net/projects/mpv-player-windows/files/libmpv/mpv-dev-x86_64-20230924-git-140d018.7z/download',
  [string]$Md5       = 'e3a818b80a5de1b4f5073579166bda3a',
  [long]  $DllBytes  = 109419008
)
$ErrorActionPreference = 'Stop'

$target = Get-ChildItem -Path $BundleDir -Recurse -Filter 'libmpv-2.dll' | Select-Object -First 1
if (-not $target) {
  throw "no libmpv-2.dll under $BundleDir - the media_kit Windows package did not land where expected"
}
$oldBytes = $target.Length
Write-Host "shipped libmpv-2.dll: $($target.FullName) $oldBytes bytes"

$work = Join-Path $env:RUNNER_TEMP 'libmpv-swap'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$archivePath = Join-Path $work $Archive
if (-not (Test-Path $archivePath)) {
  Write-Host "downloading $Url"
  Invoke-WebRequest -Uri $Url -OutFile $archivePath -MaximumRedirection 10
}
$got = (Get-FileHash -Algorithm MD5 -Path $archivePath).Hash.ToLower()
if ($got -ne $Md5.ToLower()) {
  throw "archive md5 is $got, expected $Md5 - refusing to swap"
}
Write-Host "archive md5 ok: $got"

$extract = Join-Path $work 'x'
if (Test-Path $extract) { Remove-Item -Recurse -Force $extract }
New-Item -ItemType Directory -Force -Path $extract | Out-Null
# 7-Zip is on the windows-latest image, but a step that depends on PATH is a
# step that fails on a different image, so the install location is the fallback.
$sevenZip = (Get-Command 7z -ErrorAction SilentlyContinue).Source
if (-not $sevenZip) {
  $candidate = Join-Path $env:ProgramFiles '7-Zip\7z.exe'
  if (Test-Path $candidate) { $sevenZip = $candidate }
}
if (-not $sevenZip) { throw 'no 7z on this runner and none in Program Files - cannot unpack the archive' }
Write-Host "using $sevenZip"
& $sevenZip x -y "-o$extract" $archivePath | Out-Null
if ($LASTEXITCODE -ne 0) { throw "7z failed with $LASTEXITCODE" }

$newDll = Join-Path $extract 'libmpv-2.dll'
if (-not (Test-Path $newDll)) { throw "no libmpv-2.dll in the archive" }
$newBytes = (Get-Item $newDll).Length
if ($newBytes -ne $DllBytes) {
  throw "extracted dll is $newBytes bytes, expected $DllBytes - the archive is not the build this was measured on"
}

Copy-Item -Force $newDll $target.FullName
$after = (Get-Item $target.FullName).Length
Write-Host "swapped: $oldBytes -> $after bytes (+$($after - $oldBytes))"
Write-Host "dll md5 now: $((Get-FileHash -Algorithm MD5 -Path $target.FullName).Hash.ToLower())"
