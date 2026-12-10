#!/usr/bin/env bash
# The gates that catch a whole class of mistake, in one command, before a push.
#
# Why this exists: twice in one night a push went out green locally and red in
# CI because the touched tests looked sufficient. The tests that were skipped
# were not related to the change - they were the gates that watch a class
# (unreachable translations, contrast, the analyze budget), and a rule you have
# to remember at two in the morning is a rule that fails eventually.
#
# Run: tool/gates.sh            - aggregate and print the gate's single line
#      tool/gates.sh --shard 2/6 - run this shard of the suite and record it
#
# Sharding exists because a gate that only closes on a machine fast enough to
# finish the whole suite inside one shell window is a gate that gets skipped
# exactly where it is needed most. The split is the gate's own: each shard
# records what it ran, into a state directory keyed by the tree, and the
# closing invocation prints one line from those records. A shard that started
# and never reported reads as not-run - never as a pass, never as an absence.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
export PATH="${HOME}/flutter/bin:${PATH}"

fail=0
say() { printf '\n== %s\n' "$*"; }

# The tree this run is about: the files, not the commit that names them.
#
# It hashes the content tree plus anything uncommitted, deliberately not the
# commit id. Every push here ends with a [skip ci] amend, and keying on HEAD
# made the gate's line belong to the commit before the amend - the line looked
# clean while the pushed commit was, by the gate's own rule, unmeasured. A
# message-only amend does not change a byte of what was tested, so it must not
# throw the measurement away; a change to any file still does.
# The key is derived from bytes and from nothing else:
#   - the tracked content tree, so a commit that only rewrites its message is
#     the same tree;
#   - the diff against it, so any edit to a tracked file is a new tree;
#   - every untracked file that is not ignored, by name and by content, so a
#     test file that has been written but not added is measured and cannot slip
#     past the key.
# .gates/ itself is gitignored, which is what keeps the records out of the key
# they produce - a key that hashed its own output would change every time it
# was used.
tree_key() {
  {
    git rev-parse HEAD^{tree} 2>/dev/null
    git diff HEAD 2>/dev/null
    git ls-files -o --exclude-standard -z 2>/dev/null
    git ls-files -o --exclude-standard -z 2>/dev/null | xargs -0 -r sha256sum 2>/dev/null
  } | sha256sum | cut -c1-16
}
TREE=$(tree_key)
STATE=".gates/${TREE}"
FLOOR=600

shard_arg=''
while [ $# -gt 0 ]; do
  case "$1" in
    --shard) shard_arg="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1"; exit 2 ;;
  esac
done

# 1. The analyze budget. Read from the workflow, so this cannot drift from CI:
#    a number typed in two places is a number that disagrees eventually.
analyze_gate() {
  say 'analyze budget'
  mkdir -p "$STATE"
  budget=$(grep -oE "INFO_BUDGET: '[0-9]+'" .github/workflows/build.yml | head -1 | grep -oE '[0-9]+')
  if [ -z "${budget}" ]; then
    echo 'FAIL: could not read INFO_BUDGET from .github/workflows/build.yml'
    return 1
  fi
  flutter analyze --no-fatal-infos >/tmp/gx-analyze.txt 2>&1
  errs=$(grep -cE '^ *error •' /tmp/gx-analyze.txt)
  warns=$(grep -cE '^ *warning •' /tmp/gx-analyze.txt)
  infos=$(grep -cE '^ *info •' /tmp/gx-analyze.txt)
  echo "errors $errs, warnings $warns, infos $infos (budget $budget)"
  local rc=0
  if [ "$errs" != 0 ] || [ "$warns" != 0 ]; then
    echo 'FAIL: analyze reported errors or warnings'
    rc=1
  fi
  if [ "$infos" -gt "$budget" ]; then
    echo "FAIL: infos rose above the budget ($infos > $budget)"
    rc=1
  fi
  if [ "$infos" -lt "$budget" ]; then
    echo "NOTE: infos are below the budget ($infos < $budget) - lower the number in build.yml in the same commit that removed them"
  fi
  printf 'status=%s\nerrors=%s\nwarnings=%s\ninfos=%s\nbudget=%s\n' \
    "$([ "$rc" = 0 ] && echo pass || echo fail)" "$errs" "$warns" "$infos" "$budget" \
    > "$STATE/analyze.txt"
  return "$rc"
}

# 2. One shard of the whole suite.
#
# This used to run five files chosen for the classes they watch, and it was
# called the gate. It was not one: the suite that CI runs caught a change of
# mine that this list did not look at, on a test that had already decided what
# the header should say. A gate that produces confidence without coverage is
# worse than no gate, because the run that skips something still looks green.
#
# So: everything. If that gets slow, the answer is to make it faster or shard
# it, not to run part of it and call it the gate.
# The partition is a static list, and a static list of files is a promise that
# someone re-derives it whenever the suite changes. That promise broke: a test
# file added on the day the partition was built was measured by the plain suite
# and invisible to the sharded gate, so the gate printed "measured 919, gates
# passed" over a tree whose newest test had never run. The list is still static
# (it is packed from real per-file times, which a glob cannot reproduce), but
# the gap between the list and the tree is now a failure instead of a silence.
# The set of test files the runner would run, by the runner's own rule.
#
# `flutter test` with no arguments walks test/ recursively for files ending in
# _test.dart (flutter_tools/lib/src/commands/test.dart: _findTests uses
# listSync(recursive: true), and the command's own doc says so). A top-level
# glob here would have been the same hole the coverage check was written to
# close, one directory down: a nested test file in no shard, and a gate that
# reads as total.
test_files() {
  find test -name '*_test.dart' -type f | sort
}

coverage_gate() {
  local gaps=() stale=() dup
  local listed
  listed=$(cat tool/gate-shards/part-*.txt 2>/dev/null | grep -v '^[[:space:]]*$' | sort)
  local f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    printf '%s\n' "$listed" | grep -qxF "$f" || gaps+=("$f")
  done < <(test_files)
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ -f "$f" ] || stale+=("$f")
  done < <(printf '%s\n' "$listed")
  dup=$(printf '%s\n' "$listed" | uniq -d)
  if [ ${#gaps[@]} -gt 0 ]; then
    echo 'FAIL: test files in no shard - the partition is stale, so the gate would not measure them:'
    printf '  %s\n' "${gaps[@]}"
    echo 'Add each to a tool/gate-shards/part-N.txt (or rebuild the partition from fresh times).'
    return 1
  fi
  if [ ${#stale[@]} -gt 0 ]; then
    echo 'FAIL: the partition lists files that do not exist:'
    printf '  %s\n' "${stale[@]}"
    return 1
  fi
  if [ -n "$dup" ]; then
    echo 'FAIL: files appear in more than one shard:'
    printf '  %s\n' "$dup"
    return 1
  fi
  return 0
}

run_shard() {
  local spec="$1"
  local n="${spec%%/*}" m="${spec##*/}"
  if ! [[ "$n" =~ ^[0-9]+$ && "$m" =~ ^[0-9]+$ ]] || [ "$n" -lt 1 ] || [ "$n" -gt "$m" ]; then
    echo "bad shard '$spec' - expected N/M with 1 <= N <= M"
    return 2
  fi
  mkdir -p "$STATE"
  coverage_gate || return 1
  mapfile -t all < <(test_files)
  local total=${#all[@]}
  local start=$(( (n - 1) * total / m ))
  local end=$(( n * total / m ))
  local mine
  if [ -f "tool/gate-shards/part-${n}.txt" ]; then
    # A measured partition: the shards are packed longest-first from real
    # per-file times, so one shard is not six frame tests and another is not
    # twenty cheap ones. Rebuilt when the suite changes, never carried stale.
    mapfile -t mine < "tool/gate-shards/part-${n}.txt"
  else
    mine=("${all[@]:start:end-start}")
  fi
  local record="$STATE/shard-${n}-of-${m}.txt"
  # Written before anything runs: if this process dies, the shard reads as
  # not-run rather than as missing evidence.
  printf 'status=running\nfiles=%s\ntests=0\nfailed=0\nstarted=%s\n' \
    "${#mine[@]}" "$(date -Is)" > "$record"

  say "shard ${n}/${m}: ${#mine[@]} of ${total} files"
  if [ "$n" = 1 ]; then
    analyze_gate || fail=1
  fi

  if flutter test "${mine[@]}" >"/tmp/gx-shard-${n}.txt" 2>&1; then
    local st=pass
  else
    local st=fail
    fail=1
  fi
  local ran
  ran=$(grep -oE '\+[0-9]+' "/tmp/gx-shard-${n}.txt" | tail -1 | tr -d '+')
  local nfail
  nfail=$(grep -cE '^  /.*: .*$' "/tmp/gx-shard-${n}.txt")
  printf 'status=%s\nfiles=%s\ntests=%s\nfailed=%s\nfinished=%s\n' \
    "$st" "${#mine[@]}" "${ran:-0}" "${nfail:-0}" "$(date -Is)" > "$record"
  if [ "$st" = fail ]; then
    grep -E 'Failing tests:|^  /' "/tmp/gx-shard-${n}.txt" | head -20
    echo "FAIL: shard ${n}/${m} did not pass"
  fi
  echo "shard ${n}/${m}: ${st}, ${ran:-0} tests"
}

# 3. The closing line: counts from every shard of this tree, and a pass only
#    when nothing is failed and nothing is not-run.
aggregate() {
  if ! coverage_gate; then
    fail=1
  fi
  say 'shards for this tree'
  local measured=0 failed=0 notrun=0 shards=0 files=0
  if [ ! -d "$STATE" ]; then
    echo 'no shard has run for this tree'
  fi
  for rec in "$STATE"/shard-*.txt; do
    [ -e "$rec" ] || continue
    shards=$((shards + 1))
    local st tests nf f
    st=$(grep -m1 '^status=' "$rec" | cut -d= -f2)
    tests=$(grep -m1 '^tests=' "$rec" | cut -d= -f2)
    nf=$(grep -m1 '^failed=' "$rec" | cut -d= -f2)
    f=$(grep -m1 '^files=' "$rec" | cut -d= -f2)
    files=$((files + ${f:-0}))
    case "$st" in
      pass) measured=$((measured + ${tests:-0})); failed=$((failed + ${nf:-0})); echo "$(basename "$rec"): pass, ${tests:-0} tests" ;;
      fail) measured=$((measured + ${tests:-0})); failed=$((failed + ${nf:-0})); echo "$(basename "$rec"): FAIL, ${tests:-0} tests, ${nf:-0} failing" ;;
      *) notrun=$((notrun + 1)); echo "$(basename "$rec"): not-run ($st)" ;;
    esac
  done
  if [ -e "$STATE/analyze.txt" ]; then
    echo "analyze: $(grep -m1 '^status=' "$STATE/analyze.txt" | cut -d= -f2)"
    [ "$(grep -m1 '^status=' "$STATE/analyze.txt" | cut -d= -f2)" = pass ] || fail=1
  else
    notrun=$((notrun + 1))
    echo 'analyze: not-run'
  fi

  say 'result'
  echo "measured ${measured} tests, failed ${failed}, not-run ${notrun} (${shards} shards, ${files} files)"
  if [ "$fail" != 0 ] || [ "$failed" != 0 ] || [ "$notrun" != 0 ]; then
    echo 'GATES FAILED - do not push'
    exit 1
  fi
  if [ "$measured" -lt "$FLOOR" ]; then
    echo "FAIL: only ${measured} tests ran (floor ${FLOOR}) - the suite is not being run"
    exit 1
  fi
  echo 'gates passed'
}

if [ -n "$shard_arg" ]; then
  run_shard "$shard_arg"
  exit $?
fi

analyze_gate || fail=1
aggregate
