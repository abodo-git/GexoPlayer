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

# 2. The gates that watch a class rather than a change.
say 'class gates'
flutter test \
  test/l10n_catalogue_test.dart \
  test/a11y_test.dart \
  test/settings_test.dart \
  test/frame_test.dart \
  test/tray_test.dart || fail=1

say 'result'
if [ "$fail" != 0 ]; then
  echo 'GATES FAILED - do not push'
  exit 1
fi
echo 'gates passed'
