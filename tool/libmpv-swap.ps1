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
  # The /download path on the project page answers with an HTML interstitial on a
# runner - measured: 0.7s and an md5 of 40f7487e... - so this points at the
# mirror host that serves the archive itself.
  [string]$Url       = 'https://master.dl.sourceforge.net/project/mpv-player-windows/libmpv/mpv-dev-x86_64-20230924-git-140d018.7z?viasf=1',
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
  # curl.exe, not Invoke-WebRequest: the mirror hands off to a plain-http host,
  # and PowerShell 7 refuses to follow an insecure redirect by default - a good
  # default and the wrong tool here. curl is on the windows image and follows
  # the same redirects as the machine the hash was first taken on.
  & curl.exe -sSL --fail --retry 3 --retry-delay 2 -o $archivePath $Url
  if ($LASTEXITCODE -ne 0) { throw "curl failed with $LASTEXITCODE downloading $Url" }
}
# A wrong file is usually not a corrupted download, it is an HTML page that
# answered instead of a binary. Check the magic bytes first so the failure says
# that, rather than reporting an md5 mismatch and sending someone to look for a
# corrupt archive that does not exist.
$head = [System.IO.File]::ReadAllBytes($archivePath)[0..5]
$magic = ($head | ForEach-Object { $_.ToString('x2') }) -join ''
if ($magic -ne '377abcaf271c') {
  throw "downloaded file is not a 7z archive (first bytes $magic) - the url answered with something else"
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

# Keep the engine we ship, so the smoke test can be shown to fail on it. A
# harness that only ever runs against the DLL it is meant to bless proves
# nothing: this copy is the control.
$shipped = Join-Path $target.DirectoryName 'libmpv-2.shipped.dll'
Copy-Item -Force $target.FullName $shipped
Write-Host "shipped engine kept for the control: $shipped $((Get-Item $shipped).Length) bytes"

Copy-Item -Force $newDll $target.FullName
$after = (Get-Item $target.FullName).Length
Write-Host "swapped: $oldBytes -> $after bytes (+$($after - $oldBytes))"
Write-Host "dll md5 now: $((Get-FileHash -Algorithm MD5 -Path $target.FullName).Hash.ToLower())"
