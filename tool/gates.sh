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
#   - the working tree as content, committed or not, so the same bytes give the
#     same key before and after the commit that names them. The previous key
#     hashed HEAD's tree *plus* the diff against it, which gave one key to a
#     dirty tree and a different key to the identical content once committed:
#     a pass recorded before the commit did not carry to the commit it became,
#     and `tool/gates.sh` on the fresh commit reported 0 shards while the same
#     bytes had passed a minute earlier. `git stash create` builds a commit for
#     the working tree without touching the index, the refs or the files, so
#     the key no longer depends on whether the work has been committed yet;
#   - every untracked file that is not ignored, by name and by content, so a
#     test file that has been written but not added is measured and cannot slip
#     past the key (stash does not carry untracked files, so they are hashed
#     beside it).
# .gates/ itself is gitignored, which is what keeps the records out of the key
# they produce - a key that hashed its own output would change every time it
# was used.
tree_key() {
  {
    wip=$(git stash create 2>/dev/null)
    if [ -n "$wip" ]; then
      git rev-parse "$wip^{tree}" 2>/dev/null
    else
      git rev-parse HEAD^{tree} 2>/dev/null
    fi
    git ls-files -o --exclude-standard -z 2>/dev/null
    git ls-files -o --exclude-standard -z 2>/dev/null | xargs -0 -r sha256sum 2>/dev/null
  } | sha256sum | cut -c1-16
}
TREE=$(tree_key)
STATE=".gates/${TREE}"
FLOOR=600

shard_arg=''
touched=''
while [ $# -gt 0 ]; do
  case "$1" in
    --shard) shard_arg="${2:-}"; shift 2 ;;
    # Close the gate on the shards that hold this change, instead of all of
    # them. The set is computed here from the files that actually changed, so
    # there is no shard number for a person to type and nothing to leave out on
    # purpose: a change to a file in shard 4 makes shard 4 required, and the
    # line refuses until shard 4 has a record on this tree.
    --touched) touched=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1"; exit 2 ;;
  esac
done

# 1. The analyze budget. Read from the workflow, so this cannot drift from CI:
#    a number typed in two places is a number that disagrees eventually.
analyze_gate() {
  say 'analyze budget'
  mkdir -p "$STATE"
  # grep -m1 rather than `| head -1`: under pipefail an early-exiting reader
  # turns the writer's SIGPIPE into a failed pipeline, and this value decides
  # whether the analyze gate runs at all. It did not reproduce in 200 runs -
  # build.yml is small enough that grep finishes before head exits - so this is
  # hardening against the file growing, not a fix for an observed failure.
  budget=$(grep -m1 -oE "INFO_BUDGET: '[0-9]+'" .github/workflows/build.yml | grep -oE '[0-9]+')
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
  # The output is kept beside the record, always. A FAILED line with a blank
  # reason is unreadable: on this tree the closing invocation once printed
  # "GATES FAILED" with an empty analyze line and then passed twice on the same
  # bytes, and there was nothing to look at afterwards to say why.
  cp /tmp/gx-analyze.txt "$STATE/analyze.log" 2>/dev/null || true
  printf 'status=%s\nerrors=%s\nwarnings=%s\ninfos=%s\nbudget=%s\n' \
    "$([ "$rc" = 0 ] && echo pass || echo fail)" "$errs" "$warns" "$infos" "$budget" \
    > "$STATE/analyze.txt"
  # Every reading is kept, so a pass cannot quietly overwrite a failure that
  # happened on the same bytes.
  printf '%s status=%s errors=%s warnings=%s infos=%s\n' \
    "$(date -Is)" "$([ "$rc" = 0 ] && echo pass || echo fail)" \
    "$errs" "$warns" "$infos" >> "$STATE/analyze-history.txt"
  if [ "$rc" != 0 ] && [ -f "$STATE/analyze.log" ]; then
    echo "analyze output: $STATE/analyze.log"
    grep -m5 -E '^ *error •|^ *warning •|^ *info •' "$STATE/analyze.log"
  fi
  return "$rc"
}

# A reading that disagreed with an earlier reading of the same tree is a fact
# about the gate, not noise to be averaged away. It is recorded, and it is said
# out loud on the closing line - but it is not retried into a clean green.
unstable_note() {
  local hist="$STATE/analyze-history.txt"
  [ -f "$hist" ] || return 0
  local fails passes
  fails=$(grep -c 'status=fail' "$hist")
  passes=$(grep -c 'status=pass' "$hist")
  if [ "${fails:-0}" -gt 0 ] && [ "${passes:-0}" -gt 0 ]; then
    {
      echo "gate: analyze"
      echo "readings on this tree: $passes pass, $fails fail"
      cat "$hist"
    } > "$STATE/unstable.txt"
    echo "UNSTABLE: analyze both failed and passed on this tree ($passes pass, $fails fail)"
    echo "  readings: $STATE/unstable.txt"
  fi
  return 0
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

# The pre-push hook is a guard, so it gets the same treatment as the gate: it
# is checked mechanically rather than trusted. Both directions are crafted on
# stdin exactly as git would pass it, because a guard that only ever sees the
# case it allows proves nothing.
#
# The rule it enforces now: a push runs the suite and builds nothing, so a
# commit with no marker passes; a commit that says [ci run] would start Build &
# Package, which needs the owner's word, so it is refused unless GX_ALLOW_CI=1.
# The two cases are found by reading the messages rather than assumed, because
# a gate that hardcodes a commit which later gets rewritten is a gate that
# quietly stops checking.
hook_gate() {
  local hook=tool/githooks/pre-push
  [ -x "$hook" ] || { echo 'FAIL: pre-push hook is missing or not executable'; return 1; }
  local rc=0
  local head prev optin allowed
  head=$(git rev-parse HEAD)
  prev=$(git rev-parse HEAD~1 2>/dev/null) || prev=$head
  # Read the whole message, not the subject: the hook and the workflow both
  # grep the body, so a commit whose subject says nothing but whose body
  # mentions the token is a build push. Choosing the cases by subject found a
  # commit the hook then refused, and the gate called that a hook failure.
  optin=''
  allowed=''
  for c in $(git log --format='%H' -200); do
    msg=$(git log -1 --pretty=%B "$c")
    case "$msg" in
      *"[ci run]"*) [ -n "$optin" ] || optin=$c ;;
      *"[skip ci]"*) ;;
      *) [ -n "$allowed" ] || allowed=$c ;;
    esac
    [ -n "$optin" ] && [ -n "$allowed" ] && break
  done

  if [ -n "$allowed" ]; then
    if ! printf 'refs/heads/main %s refs/heads/main %s\n' "$allowed" \
        "$(git rev-parse "$allowed~1")" \
        | GX_ALLOW_CI=0 "$hook" origin >/dev/null 2>&1; then
      echo 'FAIL: pre-push refused a push that asks for no build'
      rc=1
    fi
  else
    echo 'NOTE: no commit in the last 200 is free of both markers, so the allowing case was not run'
  fi

  if [ -n "$optin" ]; then
    if printf 'refs/heads/main %s refs/heads/main %s\n' "$optin" \
        "$(git rev-parse "$optin~1")" \
        | GX_ALLOW_CI=0 "$hook" origin >/dev/null 2>&1; then
      echo 'FAIL: pre-push allowed a commit that says [ci run], which packages'
      rc=1
    fi
  else
    echo 'NOTE: no commit in the last 200 says [ci run], so the refusal case was not run'
  fi

  # What is not a commit range has to pass without the escape hatch: a branch
  # deletion, a tag, an up-to-date ref. A hatch that is needed for the ordinary
  # cases is a hatch that becomes routine, and a routine hatch is no guard.
  local z=0000000000000000000000000000000000000000
  local case name line
  for case in "deletion:refs/heads/gone $z refs/heads/gone $prev" \
              "tag:refs/tags/v1 $head refs/tags/v1 $z" \
              "up-to-date:refs/heads/main $head refs/heads/main $head"; do
    name=${case%%:*}
    line=${case#*:}
    if ! printf '%s\n' "$line" | GX_ALLOW_CI=0 "$hook" origin >/dev/null 2>&1; then
      echo "FAIL: pre-push refused an operation that pushes no commit ($name)"
      rc=1
    fi
  done

  # The escape hatch, and its trace: an override that leaves no record is how
  # this guard dies quietly.
  local trace="$STATE/allow-ci-check.log"
  rm -f "$trace"
  if [ -n "$optin" ] && ! printf 'refs/heads/main %s refs/heads/main %s\n' "$optin" \
      "$(git rev-parse "$optin~1")" \
      | GX_ALLOW_CI=1 GX_ALLOW_CI_REASON=gates-check GX_ALLOW_CI_LOG="$trace" \
        "$hook" origin >/dev/null 2>&1; then
    echo 'FAIL: GX_ALLOW_CI=1 did not let the build push through'
    rc=1
  fi
  if ! grep -q 'allow-ci' "$trace" 2>/dev/null; then
    echo 'FAIL: GX_ALLOW_CI=1 left no trace of the override'
    rc=1
  fi
  # Whether the hook is live in this clone. The header of the hook says what
  # the rule is and the gate proves the hook behaves; neither of those is the
  # same as git being told to run it, and a hook that is present, correct and
  # never invoked is a record claiming something it does not do. This is said,
  # not failed: a CI clone has no hooks to install, and the guard that actually
  # refuses a build is the one in build.yml, on the server.
  local installed
  installed=$(git config --get core.hooksPath 2>/dev/null || true)
  if [ "$installed" = "tool/githooks" ]; then
    echo "pre-push hook: live in this clone (core.hooksPath=$installed)"
  else
    echo "pre-push hook: NOT live in this clone (core.hooksPath=${installed:-unset}) - the server guard in build.yml is what refuses a build here"
  fi
  echo "pre-push hook: $([ "$rc" = 0 ] && echo pass || echo FAIL)"
  return "$rc"
}

coverage_gate() {
  local dup_lines=()
  # Membership is checked against an associative array built once, not with a
  # pipeline per file.
  #
  # It was a pipeline per file: printf "$listed" | grep -qxF "$f". Under
  # `set -o pipefail` that reports a gap whenever printf outlives grep -q and
  # takes a SIGPIPE, which happens once the list is bigger than a pipe buffer.
  # So the gate reported "test/zz_shot_dialogs_ar_test.dart is in no shard" on
  # a tree where it was listed, intermittently, on identical bytes - the same
  # flip-on-identical-bytes defect the analyze record was added to catch, found
  # by that record's sibling: the loop below, run eight times in a row.
  declare -A listed_set=()
  local f line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ -n "${listed_set[$line]:-}" ]; then
      dup_lines+=("$line")
    fi
    listed_set["$line"]=1
  done < <(cat tool/gate-shards/part-*.txt 2>/dev/null | grep -v '^[[:space:]]*$')
  local gaps=() stale=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ -n "${listed_set[$f]:-}" ] || gaps+=("$f")
  done < <(test_files)
  for f in "${!listed_set[@]}"; do
    [ -f "$f" ] || stale+=("$f")
  done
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
  if [ ${#dup_lines[@]} -gt 0 ]; then
    echo 'FAIL: files appear in more than one shard:'
    printf '  %s\n' "${dup_lines[@]}"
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

  # The screenshot tests are skipped unless SHOTS_DIR is set, and a test that
  # only runs when someone remembers to ask for it stops being true without
  # saying so: two of them were pressing a queue row by a name the row had
  # stopped drawing, and the gate stayed green for two days. The directory is
  # set here, so every shard runs them, and the pictures land in the state
  # directory where a render pass can look at them afterwards.
  if SHOTS_DIR="$STATE/shots" \
    flutter test "${mine[@]}" >"/tmp/gx-shard-${n}.txt" 2>&1; then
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
  # The record is the latest reading, because that is what a person looks at
  # first. The history is every reading, append-only, because a record rewritten
  # from fail to pass looks exactly like one that never failed - and the run
  # that failed is the evidence that the fix was needed. A later pass adds a
  # resolution beside the red line; it never replaces it.
  printf '%s status=%s files=%s tests=%s failed=%s\n' \
    "$(date -Is)" "$st" "${#mine[@]}" "${ran:-0}" "${nfail:-0}" \
    >> "$STATE/shard-${n}-of-${m}-history.txt"
  if [ "$st" = fail ]; then
    grep -m20 -E 'Failing tests:|^  /' "/tmp/gx-shard-${n}.txt"
    echo "FAIL: shard ${n}/${m} did not pass"
  fi
  echo "shard ${n}/${m}: ${st}, ${ran:-0} tests"
}

# A shard that failed and then passed on the same bytes is a fact about the
# gate, not noise. It is printed on the closing line, with the red line itself,
# and it is not retried into a clean green: the point is that the failure stays
# visible after the fix, in the same place as the pass.
shard_history_note() {
  local want="$1" n h rec st last fails passes rc=0 seen=0
  for n in $(seq 1 "$want"); do
    h="$STATE/shard-${n}-of-${want}-history.txt"
    [ -f "$h" ] || continue
    fails=$(grep -c 'status=fail' "$h")
    passes=$(grep -c 'status=pass' "$h")
    if [ "${fails:-0}" -gt 0 ] && [ "${passes:-0}" -gt 0 ]; then
      seen=1
      echo "UNSTABLE: shard ${n}/${want} both failed and passed on this tree ($passes pass, $fails fail)"
      echo "  readings: $h"
      grep 'status=fail' "$h" | tail -n 2 | sed 's/^/  red: /'
    fi
    # The history has to agree with the record it explains. If they disagree,
    # one of the two was edited by hand, and a hand-edited record is the shape
    # this whole file exists to make visible.
    rec="$STATE/shard-${n}-of-${want}.txt"
    if [ -f "$rec" ]; then
      st=$(grep -m1 '^status=' "$rec" | cut -d= -f2)
      last=$(tail -n 1 "$h" | sed -n 's/.*status=\([a-z]*\).*/\1/p')
      if [ -n "$last" ] && [ "$last" != "$st" ]; then
        echo "FAIL: shard ${n}/${want} record says $st but its history ends at $last"
        rc=1
      fi
    fi
  done
  [ "$seen" = 0 ] || printf 'seen\n' > "$STATE/unstable-shards.txt"
  return "$rc"
}

# The history is a guard, so it gets the same treatment as the hook and the
# analyze record: a planted failure followed by a pass has to come out as
# unstable with both lines still there, and a record that disagrees with its
# history has to fail. Without this, the note is a function nobody has seen work.
history_gate() {
  local saved="$STATE" tmp rc=0 out
  tmp=$(mktemp -d)
  STATE="$tmp"
  printf '%s status=fail files=3 tests=40 failed=2\n' "$(date -Is)" \
    > "$tmp/shard-1-of-1-history.txt"
  printf '%s status=pass files=3 tests=42 failed=0\n' "$(date -Is)" \
    >> "$tmp/shard-1-of-1-history.txt"
  printf 'status=pass\n' > "$tmp/shard-1-of-1.txt"
  out=$(shard_history_note 1)
  case "$out" in
    *UNSTABLE*) ;;
    *) echo 'FAIL: a shard that failed then passed was not reported as unstable'; rc=1 ;;
  esac
  grep -q 'status=fail' "$tmp/shard-1-of-1-history.txt" || {
    echo 'FAIL: the red reading did not survive the later pass'; rc=1; }
  grep -q 'status=pass' "$tmp/shard-1-of-1-history.txt" || {
    echo 'FAIL: the resolution was not recorded beside the red reading'; rc=1; }
  printf 'status=fail\n' > "$tmp/shard-1-of-1.txt"
  if shard_history_note 1 >/dev/null 2>&1; then
    echo 'FAIL: a record disagreeing with its history was not caught'; rc=1
  fi
  STATE="$saved"
  rm -rf "$tmp"
  rm -f "$STATE/unstable-shards.txt"
  echo "shard history: $([ "$rc" = 0 ] && echo pass || echo FAIL)"
  return "$rc"
}

# The override trace has to travel with the repository. A record of every use
# of the escape hatch that lives on one machine is not a record: a fresh clone
# would show the hatch was never used, which is exactly what a lot of quiet use
# looks like. So the file is tracked, and this fails if a later .gitignore edit
# or a careless `git rm` takes it back out.
trace_gate() {
  local trace=.gates/allow-ci.log
  local rc=0 first
  if git check-ignore -q "$trace" 2>/dev/null; then
    echo "FAIL: $trace is git-ignored, so the override trail does not travel"
    rc=1
  fi
  if ! git ls-files --error-unmatch "$trace" >/dev/null 2>&1; then
    echo "FAIL: $trace is not tracked, so a clone has no override trail"
    rc=1
  fi
  if [ ! -f "$trace" ]; then
    echo "FAIL: $trace is missing"
    rc=1
  else
    first=$(head -n 1 "$trace")
    case "$first" in
      '# Append-only'*) ;;
      *) echo "FAIL: $trace lost its append-only header"; rc=1 ;;
    esac
    # The lines carry times, so they have to be non-decreasing. That catches a
    # backdated line inserted by hand, which is the shape a tidy-up takes; it
    # cannot catch a line deleted off the end, and no text file can. Same
    # offset assumed, which is true here and is why this is one comparison.
    local times
    times=$(grep -v '^#' "$trace" | awk 'NF {print $1}')
    if [ -n "$times" ] && ! printf '%s\n' "$times" | LC_ALL=C sort -c 2>/dev/null; then
      echo "FAIL: $trace is out of order - a line was inserted, not appended"
      rc=1
    fi
  fi
  echo "override trace: $([ "$rc" = 0 ] && echo tracked || echo FAIL)"
  return "$rc"
}

. tool/gate-shards/required.sh

# The guard tests. Every cycle, whatever the tree.
#
# The rules the rest of the work depends on live in the files whose names end in
# _guard_test.dart, and they used to run only when a change happened to land in
# the shard that holds them. The engine change at e2987af passed the analyzer,
# shard 1 and ten adjacent files locally and was refused on Windows by the
# unawaited guard: the local line had a hole where the guard tests live. They are
# seconds of work, so they run here, by name - and the line names the ones it
# ran, so a set that loses one reads as a shorter line rather than as a shorter
# silence.
guard_gate() {
  say 'guard tests'
  local files
  files=$(dart run tool/guard_gate_main.dart --list test 2>/dev/null)
  if [ -z "$files" ]; then
    echo 'guard tests: none found - a set that ran nothing is not a pass'
    return 1
  fi
  mkdir -p "$STATE"
  flutter test $files >"$STATE/guards.log" 2>&1
  local rc=$?
  dart run tool/guard_gate_main.dart --line "$STATE/guards.log" "$rc" $files
  local grc=$?
  # The census rides with the guards because it is the same kind of check: every
  # call that reaches a decoder either names its side or says why it does not.
  # Its counts print every cycle, so a number that moves is seen rather than
  # remembered.
  dart run tool/decoder_census_main.dart lib/core/audio_engine.dart
  local crc=$?
  if [ "$grc" != 0 ] || [ "$crc" != 0 ]; then
    return 1
  fi
  return 0
}

# 3. The closing line: counts from every shard of this tree, and a pass only
#    when nothing is failed and nothing is not-run.
aggregate() {
  if ! coverage_gate; then
    fail=1
  fi
  if ! hook_gate; then
    fail=1
  fi
  if ! trace_gate; then
    fail=1
  fi
  if ! history_gate; then
    fail=1
  fi
  if ! guard_gate; then
    fail=1
  fi
  say 'shards for this tree'
  local measured=0 failed=0 notrun=0 shards=0 files=0
  if [ ! -d "$STATE" ]; then
    echo 'no shard has run for this tree'
  fi
  for rec in "$STATE"/shard-*.txt; do
    [ -e "$rec" ] || continue
    # The append-only histories live beside the records and end in .txt too, so
    # the first version of this loop counted each one as a shard and printed
    # "not-run" six times over its own evidence.
    case "$rec" in *-history.txt) continue ;; esac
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
  # A shard with no record for this tree is not a pass and not an absence: it is
  # a hole. The loop above only sees the records that exist, so on its own it
  # prints "5 shards" and "not-run 0" and passes - which happened here, when a
  # shard had run against the uncommitted tree and the commit moved the key.
  local want n missing=()
  want=$(ls tool/gate-shards/part-*.txt 2>/dev/null | wc -l)
  local required='' bychoice=() docs_only=0
  if [ -n "$touched" ]; then
    if ! required=$(required_shards); then
      fail=1
      echo 'FAIL: --touched has no anchor - no complete run of this gate is on record, so the change cannot be computed. Run the full set.'
      required=''
    else
      echo "changed files put these shards on the hook: ${required:-none}"
      if [ "$required" = "docs" ]; then
        # Documentation only: no test covers a markdown file, so there is no
        # shard to require - and the line says that rather than closing quietly
        # on nothing.
        docs_only=1
        required=''
        echo 'documentation only: no test covers a markdown file, so no shard is required; the analyzer and the hook gate still ran, and the suite is not measured locally'
      fi
      if [ -z "$required" ] && [ "$docs_only" = 0 ]; then
        # Nothing to compare is not a licence to measure nothing: an empty set
        # would close the gate on zero shards and print a pass, which is the
        # defect this whole file exists to catch, one level up.
        fail=1
        echo 'FAIL: --touched computed no shard - either nothing changed since the last complete run, or the change is in files no test covers. Run the full set.'
      fi
      for n in $(seq 1 "$want"); do
        case " $required " in *" $n "*) ;; *) bychoice+=("$n") ;; esac
      done
    fi
  fi
  # By name, not by count. Counting the records that exist answers "how many did
  # I find" when the question is "was every shard there": a shard that ran twice
  # and one that never ran give the same count as a complete set.
  for n in $(seq 1 "$want"); do
    if [ -n "$touched" ] && [ -n "$required" ]; then
      case " $required " in *" $n "*) ;; *) continue ;; esac
    fi
    [ -f "$STATE/shard-${n}-of-${want}.txt" ] || missing+=("$n")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    fail=1
    echo "FAIL: no record for shard(s) ${missing[*]} of ${want} on this tree - a shard that never ran is not a pass"
  fi
  if ! shard_history_note "$want"; then
    fail=1
  fi
  if [ -e "$STATE/analyze.txt" ]; then
    echo "analyze: $(grep -m1 '^status=' "$STATE/analyze.txt" | cut -d= -f2)"
    [ "$(grep -m1 '^status=' "$STATE/analyze.txt" | cut -d= -f2)" = pass ] || fail=1
  else
    notrun=$((notrun + 1))
    echo 'analyze: not-run'
  fi

  say 'result'
  echo "measured ${measured} tests, failed ${failed}, not-run ${notrun} (${shards} shards, ${files} files)"
  # The count of tests that actually ran, against the last gate run, so a drop
  # is a line rather than a feeling. Sixty-six screenshot tests were skipped
  # quietly for as long as they existed and no line ever said so; a number that
  # is printed with its own history cannot go quiet without being seen.
  local last_ran delta
  delta=''
  # The comparison is against the last complete run, so a partial run has to
  # say that rather than print a drop that is only the shards it did not run.
  if [ -n "$touched" ]; then
    delta=' (partial run: compare with the last full run, not with this line)'
  elif [ -f .gates/last-ran.txt ]; then
    last_ran=$(tr -dc '0-9' < .gates/last-ran.txt)
    if [ -n "$last_ran" ] && [ "$last_ran" -gt 0 ]; then
      if [ "$measured" -gt "$last_ran" ]; then
        delta=" (+$((measured - last_ran)) since the last gate run)"
      elif [ "$measured" -lt "$last_ran" ]; then
        delta=" (-$((last_ran - measured)) since the last gate run - tests went quiet: find them before this lands)"
      else
        delta=' (same as the last gate run)'
      fi
    fi
  fi
  echo "ran ${measured} tests${delta}"
  if [ "$fail" != 0 ] || [ "$failed" != 0 ] || [ "$notrun" != 0 ]; then
    echo 'GATES FAILED - do not push'
    exit 1
  fi
  # A complete green run is the anchor the next --touched compares against. It
  # is written only here, only when every shard has a record and nothing is
  # failed, so the anchor is always a tree this gate actually measured.
  if [ -z "$touched" ] && [ ${#missing[@]} -eq 0 ]; then
    mkdir -p .gates
    tree_manifest > .gates/last-complete-manifest.txt
    printf '%s\n' "$TREE" > .gates/last-complete-tree.txt
  fi
  if [ -n "$touched" ] && [ ${#bychoice[@]} -gt 0 ]; then
    echo "not run by choice, and named so it cannot pass for measured: shard(s) ${bychoice[*]} of ${want} - the files they hold did not change"
  fi
  if [ -z "$touched" ] && [ "$measured" -lt "$FLOOR" ]; then
    echo "FAIL: only ${measured} tests ran (floor ${FLOOR}) - the suite is not being run"
    exit 1
  fi
  # A promise that lives only in a comment is allowed, but it has to say so and
  # it has to say why nobody can check it. Printing the count every time is what
  # stops that pile growing quietly into the thing nobody reads.
  local observed
  observed=$(grep -r 'observed, not enforced:' lib --include=*.dart 2>/dev/null | wc -l)
  echo "observed-not-enforced comments: ${observed} (each carries why it cannot be checked)"
  # Same idea for the catches that throw the error away: the reason has to sit
  # next to the catch rather than in a list somewhere else, and the count keeps
  # the pile visible on every run instead of letting it grow quietly.
  local carries
  carries=$(grep -r 'error carries nothing:' lib --include=*.dart 2>/dev/null | wc -l)
  echo "catches whose error carries nothing: ${carries} (each says why, at the catch)"

  if [ "$fail" = 0 ] && [ "$failed" = 0 ] && [ "$notrun" = 0 ]; then
    if [ -z "$touched" ]; then
      mkdir -p .gates && printf '%s\n' "$measured" > .gates/last-ran.txt
    fi
  fi
  unstable_note
  if [ -f "$STATE/unstable.txt" ] || [ -f "$STATE/unstable-shards.txt" ]; then
    echo 'gates passed, with an unstable reading recorded - see the UNSTABLE line above'
  else
    echo 'gates passed'
  fi
}

# A commit that changes no files cannot be shipped.
#
# One did: the changes were measured in the working tree, the commit was written
# without staging them, and the tree it recorded was its parent's. Every signal
# afterwards - a green gate, a confirmed remote hash - described the previous
# commit while the report said a fix had landed. A habit would not have caught it
# at that hour; this does.
empty_commit() {
  git rev-parse --verify -q HEAD >/dev/null || return 0
  git rev-parse --verify -q HEAD^ >/dev/null || return 0
  local here parent
  here=$(git rev-parse 'HEAD^{tree}')
  parent=$(git rev-parse 'HEAD^^{tree}')
  if [ "$here" = "$parent" ]; then
    echo "REFUSED: $(git rev-parse --short HEAD) changes no files against $(git rev-parse --short HEAD^) - an empty commit cannot be shipped"
    return 1
  fi
  return 0
}

if [ -n "$shard_arg" ]; then
  empty_commit || exit 1
  run_shard "$shard_arg"
  rc=$?
  # The guard tests run on a shard run too. The rules they hold are not in this
  # shard, which is exactly how the hole opened: a cycle that ran its shard and
  # stopped would be the same cycle that let e2987af through.
  if ! guard_gate; then
    rc=1
  fi
  if [ "$rc" != 0 ]; then
    echo 'GATES FAILED - do not push'
  fi
  exit $rc
fi

empty_commit || exit 1
analyze_gate || fail=1
aggregate
