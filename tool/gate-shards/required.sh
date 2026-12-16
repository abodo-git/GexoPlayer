#!/usr/bin/env bash
# Which shards hold a change: the shell half, and only the shell half.
#
# The mapping itself is Dart (tool/gate_shards.dart) and is tested in process by
# test/gate_shards_test.dart. It lived here first, and a Dart test that spawned a
# shell to drive it reported nothing on Windows twice - exit 1 with an empty
# message, from a check that looked like it had run. So what is left here is the
# part that genuinely needs a shell: list the tree, compare it with the last
# complete run, and hand the two manifests to Dart.
#
# tree_manifest prints "hash path" for every file, committed or not - the same
# material the tree key is built from, in a form that can be compared.

tree_manifest() {
  {
    git ls-files -z 2>/dev/null
    git ls-files -o --exclude-standard -z 2>/dev/null
  } | while IFS= read -r -d '' f; do
    [ -f "$f" ] && printf '%s %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"
  done | LC_ALL=C sort -k2
}

# required_shards PARTDIR [BASE] [NOW]
#
# Prints the shard numbers that hold the change, "docs" when only markdown
# changed, or nothing when no shard holds it. Returns non-zero only when the
# base is missing or Dart itself failed, and it says which.
required_shards() {
  local partdir="${1:-tool/gate-shards}"
  local base="${2:-.gates/last-complete-manifest.txt}"
  local now="${3:-}"
  [ -f "$base" ] || return 1
  # The interpreter is a requirement, so say so: a wrapper that cannot find
  # dart and fails with nothing is the fault this file was rewritten to remove.
  if ! command -v dart >/dev/null 2>&1; then
    echo "required_shards: dart is not on PATH. tool/gate_shards_main.dart needs it (flutter's bin directory carries one)." >&2
    return 1
  fi
  if [ -z "$now" ]; then
    now=/tmp/gx-manifest-now.txt
    tree_manifest > "$now" || return 1
  fi
  local out
  local err=/tmp/gx-shards-err.txt
  if ! out=$(dart run tool/gate_shards_main.dart --base "$base" --now "$now" --parts "$partdir" 2>"$err"); then
    # Say what Dart said, rather than failing silently: the silent failure is
    # what made the old version unusable on Windows.
    echo "gate_shards_main failed: $(cat "$err" 2>/dev/null)" >&2
    return 1
  fi
  printf '%s\n' "$out"
}
