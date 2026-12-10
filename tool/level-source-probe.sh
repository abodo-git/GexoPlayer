#!/usr/bin/env bash
# Prove where the level meter's numbers come from.
#
# The meter reads a level out of mpv's filter metadata. Everything about it is
# tested except that property path, because the machine that built it has no
# audio output and no mpv. This script is the missing half: mpv with a null
# audio output still runs its filter graph and simply discards the samples, so
# the property is produced without a sound card.
#
# Three things are asserted, and the script fails loudly rather than reporting a
# green on a probe that never reached its state:
#   1. the property reads a number while a tone plays through the labelled
#      astats filter;
#   2. two tones twenty decibels apart read twenty decibels apart, which a path
#      returning a constant cannot pass;
#   3. with no filter in the chain the property is absent, so the "nothing is
#      measuring" case is measured rather than assumed.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

tone() {
  python3 - "$1" "$2" <<'PY'
import math, struct, sys, wave

path, db = sys.argv[1], float(sys.argv[2])
rate, secs = 44100, 2
amp = 10 ** (db / 20.0)
frames = bytearray()
for i in range(rate * secs):
    v = max(-1.0, min(1.0, amp * math.sin(2 * math.pi * 440 * i / rate)))
    frames += struct.pack('<h', int(v * 32767))
with wave.open(path, 'w') as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    w.writeframes(bytes(frames))
PY
}

# Print what mpv reports for one property, with the last non-empty line taken.
# The terminal status line is what carries a property expansion, so terminal
# output stays on: --no-terminal or --really-quiet silences it, and a probe that
# silences its own source reports "nothing" for everything.
read_property() {
  local file="$1" prop="$2"
  shift 2
  mpv --no-video --ao=null --msg-level=all=no \
      --term-status-msg="\${$prop}" \
      --length=2 "$@" "$file" 2>&1 |
    tr -d '\r' |
    grep -v '^$' |
    tail -1
}

# The largest number in a line, or nothing.
numbers_in() {
  grep -oE -- '-?[0-9]+(\.[0-9]+)?' | sort -g | tail -1
}

tone "$tmp/loud.wav" -6
tone "$tmp/quiet.wav" -26

af='@gxlevel:lavfi=[astats=metadata=1:reset=1]'

# What mpv actually calls the keys. mpv surfaces a filter's frame metadata
# under af-metadata/<label>/<key>, and ffmpeg's astats names its keys with the
# lavfi prefix. Which shape arrives is exactly the thing this probe is for, so
# the raw map is printed when nothing matches.
raw="$(read_property "$tmp/loud.wav" 'af-metadata' --af="$af")" || raw=""
echo "af-metadata as mpv reports it: ${raw:0:400}"

candidates=(
  'af-metadata/gxlevel/lavfi.astats.Overall.RMS_level'
  'af-metadata/gxlevel/Overall/RMS_level'
  'af-metadata/gxlevel/lavfi.astats.Overall.Peak_level'
  'af-metadata/gxlevel/Overall/Peak_level'
)

prop=""
for c in "${candidates[@]}"; do
  probe="$(read_property "$tmp/loud.wav" "$c" --af="$af" | numbers_in)" || probe=""
  echo "  $c -> ${probe:-<nothing>}"
  if [ -n "$probe" ] && [ -z "$prop" ]; then
    prop="$c"
  fi
done

loud=""
quiet=""
unfiltered=""
if [ -n "$prop" ]; then
  loud="$(read_property "$tmp/loud.wav" "$prop" --af="$af" | numbers_in)" || loud=""
  quiet="$(read_property "$tmp/quiet.wav" "$prop" --af="$af" | numbers_in)" || quiet=""
  unfiltered="$(read_property "$tmp/loud.wav" "$prop" | numbers_in)" || unfiltered=""
fi

echo "loud   -6 dB tone reads: ${loud:-<nothing>}"
echo "quiet -26 dB tone reads: ${quiet:-<nothing>}"
echo "no filter in the chain:  ${unfiltered:-<nothing>}"

fail() {
  echo "::error::$1"
  exit 1
}

[ -n "$loud" ] || fail "the property never read a number with the filter in the chain: af-metadata/gxlevel/Overall/RMS_level is not reachable, so the meter has no source"
[ -n "$quiet" ] || fail "the quiet tone produced no reading"
[ -z "$unfiltered" ] || fail "the property read $unfiltered with no filter in the chain, so a reading does not prove anything is measuring"

# The two tones differ by 20 dB. Allow slack for mpv's windowing, but not so
# much that a constant would pass: anything under 10 dB of difference means the
# reading is not following the audio.
python3 - "$loud" "$quiet" <<'PY'
import sys
loud, quiet = float(sys.argv[1]), float(sys.argv[2])
gap = loud - quiet
print(f'measured gap: {gap:.2f} dB (expected about 20)')
if gap < 10:
    print('::error::the readings do not follow the tones, so the level is not measuring the audio')
    sys.exit(1)
PY

echo "level source verified"
