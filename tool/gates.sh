#!/usr/bin/env bash
# The gates that catch a whole class of mistake, in one command, before a push.
#
# Why this exists: twice in one night a push went out green locally and red in
# CI because the touched tests looked sufficient. The tests that were skipped
# were not related to the change - they were the gates that watch a class
# (unreachable translations, contrast, the analyze budget), and a rule you have
# to remember at two in the morning is a rule that fails eventually.
#
# Run: tool/gates.sh   (from the repo root; needs flutter on PATH or ~/flutter)
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
export PATH="${HOME}/flutter/bin:${PATH}"

fail=0
say() { printf '\n== %s\n' "$*"; }

# 1. The analyze budget. Read from the workflow, so this cannot drift from CI:
#    a number typed in two places is a number that disagrees eventually.
say 'analyze budget'
budget=$(grep -oE "INFO_BUDGET: '[0-9]+'" .github/workflows/build.yml | head -1 | grep -oE '[0-9]+')
if [ -z "${budget}" ]; then
  echo 'FAIL: could not read INFO_BUDGET from .github/workflows/build.yml'
  fail=1
else
  flutter analyze --no-fatal-infos >/tmp/gx-analyze.txt 2>&1
  errs=$(grep -cE '^ *error •' /tmp/gx-analyze.txt)
  warns=$(grep -cE '^ *warning •' /tmp/gx-analyze.txt)
  infos=$(grep -cE '^ *info •' /tmp/gx-analyze.txt)
  echo "errors $errs, warnings $warns, infos $infos (budget $budget)"
  if [ "$errs" != 0 ] || [ "$warns" != 0 ]; then
    echo 'FAIL: analyze reported errors or warnings'
    fail=1
  fi
  if [ "$infos" -gt "$budget" ]; then
    echo "FAIL: infos rose above the budget ($infos > $budget)"
    fail=1
  fi
  if [ "$infos" -lt "$budget" ]; then
    echo "NOTE: infos are below the budget ($infos < $budget) - lower the number in build.yml in the same commit that removed them"
  fi
fi

# 2. The whole suite.
#
# This used to run five files chosen for the classes they watch, and it was
# called the gate. It was not one: the suite that CI runs caught a change of
# mine that this list did not look at, on a test that had already decided what
# the header should say. A gate that produces confidence without coverage is
# worse than no gate, because the run that skips something still looks green.
#
# So: everything. If that gets slow, the answer is to make it faster or shard
# it, not to run part of it and call it the gate.
say 'the whole suite'
if ! flutter test >/tmp/gx-tests.txt 2>&1; then
  grep -E '^ *[0-9]+:[0-9]+ \+[0-9]+' /tmp/gx-tests.txt | tail -3
  grep -E 'Failing tests:|^  /' /tmp/gx-tests.txt | head -20
  echo 'FAIL: the test suite did not pass'
  fail=1
else
  # "All tests passed" is also true of a run that matched nothing, so the count
  # is checked against a floor. Lower the floor only in the commit that removes
  # tests, and only by as much as it removed.
  ran=$(grep -oE '\+[0-9]+' /tmp/gx-tests.txt | tail -1 | tr -d '+')
  echo "tests passed: ${ran:-0} (floor 600)"
  if [ "${ran:-0}" -lt 600 ]; then
    echo "FAIL: only ${ran:-0} tests ran - the suite is not being run"
    fail=1
  fi
fi

say 'result'
if [ "$fail" != 0 ]; then
  echo 'GATES FAILED - do not push'
  exit 1
fi
echo 'gates passed'
