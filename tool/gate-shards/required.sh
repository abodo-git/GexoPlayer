#!/usr/bin/env bash
# Which shards hold a change. Sourced by tool/gates.sh, and runnable on its own
# so the computation can be tested with planted input instead of trusted.
#
# The set is computed and never typed: a change to a file listed in a shard
# puts that shard on the hook, and a change to a library file puts every shard
# holding a test that imports it. A file nothing imports (a workflow, a doc, a
# tool) holds no test and requires no shard - the caller refuses an empty set
# rather than closing the gate on nothing.

# What the tree contains, by path and content, committed or not: the same
# material the tree key is built from, in a form that can be compared. A key
# says two trees differ; a manifest says which files.
tree_manifest() {
  {
    git ls-files -z 2>/dev/null
    git ls-files -o --exclude-standard -z 2>/dev/null
  } | while IFS= read -r -d '' f; do
    [ -f "$f" ] && printf '%s %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"
  done | LC_ALL=C sort -k2
}

# The files that differ from the last tree this gate closed completely. Without
# that anchor there is nothing to compare against, so the caller falls back to
# the full set and says why: guessing a base is how a gate measures the wrong
# thing quietly.
changed_files() {
  local base="${1:-.gates/last-complete-manifest.txt}"
  local now="${2:-}"
  [ -f "$base" ] || return 1
  if [ -z "$now" ]; then
    now=/tmp/gx-manifest-now.txt
    tree_manifest > "$now"
  fi
  awk 'NR==FNR { h[$2]=$1; next }
       { if (!($2 in h) || h[$2] != $1) print $2; delete h[$2] }
       END { for (f in h) print f }' "$base" "$now" | LC_ALL=C sort -u
}

# Which shards hold the change, worked out from the partition and from what the
# tests import - not from a list somebody wrote.
required_shards() {
  local changed f p n t pkg
  local partdir="${1:-tool/gate-shards}"
  changed=$(changed_files "${2:-}" "${3:-}") || return 1
  [ -n "$changed" ] || { echo ''; return 0; }
  local -a req=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    local found=''
    for p in "$partdir"/part-*.txt; do
      if grep -qxF "$f" "$p"; then
        found=${p##*part-}; found=${found%.txt}
        req+=("$found")
        break
      fi
    done
    [ -n "$found" ] && continue
    # Not a test in the partition: every shard holding a test that imports it.
    # A changed library file is measured where it is used, which is the honest
    # mapping; a file nothing imports (a workflow, a doc, this script) holds no
    # test and requires no shard - and the caller refuses an empty set rather
    # than closing the gate on nothing.
    # Two ways a test can hold a file: it imports it (a library file, by its
    # package path) or it names it (a tool, a workflow, anything a test drives
    # by path). Both are read off the tests themselves; neither is a list
    # somebody maintains.
    pkg=$(printf '%s' "$f" | sed -n 's|^lib/|package:gexoplayer/|p')
    needle=${pkg:-$f}
    for p in "$partdir"/part-*.txt; do
      n=${p##*part-}; n=${n%.txt}
      while IFS= read -r t; do
        [ -f "$t" ] || continue
        if grep -qF "$needle" "$t"; then req+=("$n"); break; fi
      done < "$p"
    done
  done <<< "$changed"
  if [ ${#req[@]} -eq 0 ]; then
    # Nothing holds a test. If every changed file is documentation, that is a
    # fact worth naming rather than an empty answer: a markdown file is not
    # measured by any test, and the caller says so out loud instead of closing
    # on nothing. Anything else with no shard is refused there.
    local all_docs=1 f2
    while IFS= read -r f2; do
      [ -n "$f2" ] || continue
      case "$f2" in
        *.md) ;;
        *) all_docs=0; break ;;
      esac
    done <<< "$changed"
    [ "$all_docs" = 1 ] && echo 'docs'
    return 0
  fi
  printf '%s\n' "${req[@]}" | LC_ALL=C sort -un | tr '\n' ' '
}

