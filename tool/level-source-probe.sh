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

# Print the largest number mpv reported, or nothing at all.
read_level() {
  local file="$1"
  shift
  mpv --no-video --ao=null --really-quiet --no-terminal \
      --term-status-msg='${af-metadata/gxlevel/Overall/RMS_level}' \
      --length=2 "$@" "$file" 2>&1 |
    tr -d '\r' |
    grep -oE -- '-?[0-9]+(\.[0-9]+)?' |
    sort -g |
    tail -1
}

tone "$tmp/loud.wav" -6
tone "$tmp/quiet.wav" -26

af='@gxlevel:lavfi=[astats=metadata=1:reset=1]'

loud="$(read_level "$tmp/loud.wav" --af="$af")" || loud=""
quiet="$(read_level "$tmp/quiet.wav" --af="$af")" || quiet=""
unfiltered="$(read_level "$tmp/loud.wav")" || unfiltered=""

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
