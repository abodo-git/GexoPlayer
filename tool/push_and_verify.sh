#!/bin/sh
# Push main, then start the Windows gate for the head just pushed, as one act.
#
# Why this exists: ordinary pushes carry [skip ci], so a commit on main has no
# CI status of its own and main is green only because somebody dispatched a run
# afterwards. A green that depends on remembering the second half is the same
# shape as the defect this gate was built to catch. So the push and the
# dispatch are one command, and it prints the run it created.
#
# Usage: GITHUB_TOKEN=... tool/push_and_verify.sh
# The token is read from the environment and never written anywhere.
set -eu

repo=abodo-git/GexoPlayer
workflow=windows-gate.yml
: "${GITHUB_TOKEN:?set GITHUB_TOKEN to a token that can push and dispatch}"

# Only fast-forward: a push that would rewrite main is a mistake, not a step.
git fetch -q origin main
if [ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ]; then
  echo "nothing to push: main is already $(git rev-parse --short HEAD)"
else
  if [ "$(git merge-base HEAD FETCH_HEAD)" != "$(git rev-parse FETCH_HEAD)" ]; then
    echo "refusing: main has moved and this push is not a fast-forward" >&2
    exit 1
  fi
  # The token answers git's prompt through a temporary helper, so it never
  # appears in the remote URL or in the process list.
  askpass=$(mktemp)
  trap 'rm -f "$askpass"' EXIT
  cat > "$askpass" <<'ASKPASS'
#!/bin/sh
case "$1" in
  *Username*) printf '%s\n' x-access-token ;;
  *Password*) printf '%s\n' "$GITHUB_TOKEN" ;;
  *) exit 1 ;;
esac
ASKPASS
  chmod 700 "$askpass"
  # The URL is written out rather than taken from `origin`, because a remote
  # configured as https://x-access-token:@github.com/... carries an empty
  # password and git never asks for one.
  GIT_ASKPASS="$askpass" GIT_TERMINAL_PROMPT=0 \
    git -c credential.helper= push "https://github.com/$repo.git" \
    HEAD:refs/heads/main
fi

sha=$(git rev-parse HEAD)
echo "head $sha"

# The dispatch names the branch, so the run is on whatever main is now; the
# check below refuses to report a run whose head is not this one.
curl -sS -o /dev/null -w 'dispatch http=%{http_code}\n' \
  -X POST \
  -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$repo/actions/workflows/$workflow/dispatches" \
  -d '{"ref":"main"}'

run=''
for _ in 1 2 3 4 5 6 7 8 9 10; do
  sleep 3
  run=$(curl -sS -H "Authorization: Bearer $GITHUB_TOKEN" \
    "https://api.github.com/repos/$repo/actions/workflows/$workflow/runs?event=workflow_dispatch&per_page=5" \
    | jq -r --arg sha "$sha" '.workflow_runs[]? | select(.head_sha == $sha) | .id' \
    | head -1)
  [ -n "$run" ] && break
done

if [ -z "$run" ]; then
  echo "dispatched, but no run for $sha appeared within 30s - read the run list" >&2
  exit 1
fi
echo "run $run https://github.com/$repo/actions/runs/$run"
