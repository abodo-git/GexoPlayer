# The engine swap: what exactly is being shipped, and under what licence

This file is the pin and the licence record for the libmpv swap on
`feat/engine-swap`. Nothing containing this DLL goes to a release until every
open item at the bottom is closed. The swap itself is reversible: it is
`tool/libmpv-swap.ps1` plus two steps in the windows job, and deleting them
restores the engine we have been shipping.

## The artifact

| field | value |
| --- | --- |
| file | `mpv-dev-x86_64-20230924-git-140d018.7z` |
| source | https://sourceforge.net/projects/mpv-player-windows/files/libmpv/ (shinchiro's builds) |
| date | 2023-09-24 (archive timestamps on every member) |
| mpv commit | `140d018` |
| archive md5 | `e3a818b80a5de1b4f5073579166bda3a` |
| archive bytes | 27,836,265 |
| `libmpv-2.dll` bytes | 109,419,008 |
| libavformat / libavcodec | Lavf60.13.100 / Lavc60.27.100 |
| `MPV_CLIENT_API_VERSION` | 2.1 (identical to the DLL we ship today) |

The DLL we ship today, for comparison: media_kit's Windows build from the same
day (mpv `652a1dd`), archive 5,392,413 bytes, DLL 15,525,902 bytes, Lavf60.3.100,
same client API version 2.1, and 11 audio filters with no `astats`.

Both hashes are enforced in `tool/libmpv-swap.ps1`: the download is refused if
the archive md5 differs, and the extracted DLL is refused if its size differs.
A URL that starts returning a different file therefore fails the build instead
of shipping quietly.

## Provenance: what is verified and what is not

Verified:
- The archive was downloaded from the project's own file browser, and the file
  name and date match the entry listed there.
- Every member of the archive carries a 2023-09-24 timestamp, and the include
  headers are present alongside the DLL.
- The DLL exports client API version 2.1, the version media_kit binds to, read
  from `include/mpv/client.h` in the same archive.

Corroborated across two mirrors: the same md5 was returned by a download from
the project page and by one from master.dl.sourceforge.net, and the file begins
with the 7z magic bytes.

Not verified, and this is the gap: no independent upstream hash record was
found. The SourceForge file page and its stats page do not publish an md5
through any path I could reach (the file URL redirects to the binary itself).
So the md5 above is our own hash of the file we downloaded, not a hash checked
against a published upstream value. Anyone relying on this pin should treat it
as "the file we tested", not "the file upstream attests to". Closing that gap
means either a published checksum or a second independent download from a
different mirror that hashes the same.

## Licence: the finding that matters

The archive is a GPL build of FFmpeg. Evidence from the binary itself: it
contains `nnedi`, which FFmpeg only compiles when configured `--enable-gpl`.
mpv is built against that FFmpeg, so the shipped libmpv is GPL, and dynamic
linking to it is enough to put the combined work under GPL obligations unless
counsel says otherwise. That is a decision about his application's licence, not
a build detail, and it is his to make.

The important part: the GPL is a property of that build, not of the feature.
The filters the analyser needs are LGPL:

- FFmpeg 6.1's `configure` marks GPL-only filters with `_filter_deps=...gpl`;
  there are 34 such markers, and none of `astats`, `showwaves`,
  `showspectrum`, `showfreqs`, `avectorscope`, `ebur128` or `showvolume` is
  among them (source: FFmpeg `release/6.1` `configure`).
- The source files themselves say so: `libavfilter/af_astats.c` and
  `libavfilter/f_ebur128.c` both carry the GNU Lesser General Public License
  header (source: FFmpeg `release/6.1`).

So there are three ways to get the analyser, and only one of them changes his
licence:

1. Ship this GPL build and accept the GPL obligations (his call, needs counsel).
2. Build libmpv + FFmpeg ourselves as LGPL with these filters enabled. Same
   filters, no licence change to the application, at the cost of owning a
   Windows build pipeline.
3. Leave the analyser out and keep the engine we have.

## Decision: route 2, and what shinchiro's build is now

Route 2 (our own LGPL build) is the chosen path, and it is cheaper than it
looked because the build system behind the DLL we already ship is public:
media-kit/libmpv-win32-audio-build. Its `packages/ffmpeg.cmake` passes
`--disable-gpl --disable-nonfree --enable-version3 --disable-filters`, and its
`packages/mpv.cmake` passes `-Dgpl=false`. So the engine we ship today is LGPL,
version 3 on the FFmpeg side, and its filter set is a whitelist we can extend.

The work is therefore: fork that build, add `astats`, `showwaves`,
`showspectrum` and whatever else the analyser needs to the whitelist, keep
`--disable-gpl`, and publish the DLL from the same CI job shape. The cost is
that upstream moves when we bump the pin, deliberately, rather than
automatically.

That makes shinchiro's archive a proof, not a candidate: it answers whether
these filters give a live meter and a visualiser on Windows, and then it is
retired. Nothing ships from it, so its GPL version never has to be determined
and nobody has to take it to counsel. Its open items below are closed by
retirement rather than by work.

## Open items before any release containing this DLL

- [x] Decision taken: route 2. The shinchiro archive is a proof only and is
      never distributed, so its licence version does not need determining.
- [ ] The LGPL build from the media-kit fork, with the whitelist extended.
- [ ] Independent verification of the archive hash against an upstream record -
      still open, but it now only affects a file we test with, not one we ship.
- [ ] Ordinary playback, ReplayGain and seek regressions on Windows with the
      swapped DLL - the smoke test proves astats works, not that nothing else
      broke.
- [ ] The measured installer size from the swapped build, replacing the
      +21.4 MB estimate.
