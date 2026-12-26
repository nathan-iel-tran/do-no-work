#!/bin/bash
# shellcheck disable=SC2016,SC2154 # check commands hold literal dollar signs, pass and fail come from the fixture
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REAL_BWRAP="$(command -v bwrap 2>/dev/null || true)"
if [ -z "$REAL_BWRAP" ] || ! "$REAL_BWRAP" --ro-bind / / --dev /dev --proc /proc --unshare-pid --unshare-ipc --tmpfs /run -- true >/dev/null 2>&1; then
  echo "skip: no usable bwrap on this host"
  echo "0 passed, 0 failed"
  exit 0
fi
mkdir -p "$REPO/.test-tmp"
OUTER="$(mktemp -d "$REPO/.test-tmp/bwrap.XXXXXX")"
export TMPDIR="$OUTER"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init
trap 'rm -rf "$TMP" "$OUTER" "${DECOY_TMP:-}" "${DECOY_RUN:-}"' EXIT

KEY=o__app__1
OK_FILE='feature.txt=hello'
clog() { cat "$TEAM_STATE_DIR/runs/$KEY.checks.log" 2>/dev/null || true; }
pr_comment() { cat "$FAKE/gh/prs/o__app__34.comment.txt" 2>/dev/null || true; }
strict_real_env() {
  fx_new_env
  fx_cfg 'del(.allow_unsandboxed_checks)'
  : >"$TMPDIR/bwrap.on"
  printf '%s' "$REAL_BWRAP" >"$TMPDIR/bwrap.real"
}
waitgone() {
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f "$1" >/dev/null 2>&1 || return 0
    sleep 0.3
  done
  return 1
}

DECOY_TMP="$(mktemp -d /tmp/ssh-dnwtest.XXXXXX)"
: >"$DECOY_TMP/agent.1"
DECOY_RUN=""
if [ -d "/run/user/$(id -u)" ] && [ -w "/run/user/$(id -u)" ]; then
  DECOY_RUN="/run/user/$(id -u)/dnw-decoy-$$"
  : >"$DECOY_RUN"
fi

echo "-- real bwrap: pid namespace, private /tmp and /run, private scratch"
strict_real_env
export DNW_PROBE_MARK=leaked
HOST_TMP="$TMPDIR"
CHILD_SLEEP=$((100000 + $$))
ISOLATION='n=$(grep -l DNW_PROBE_MARK /proc/[0-9]*/environ 2>/dev/null | wc -l | tr -d " "); echo "marks=$n"
echo "procs=$(ls /proc | grep -c "^[0-9]")"
setsid sleep '"$CHILD_SLEEP"' </dev/null >/dev/null 2>&1 &
echo started'
FILES='if [ -e "'"$DECOY_TMP"'/agent.1" ]; then echo tmp=visible; else echo tmp=hidden; fi
if [ -n "'"$DECOY_RUN"'" ] && [ -e "'"$DECOY_RUN"'" ]; then echo run=visible; else echo run=hidden; fi
d="$(ls -d '"$TMPDIR"'/team-dispatch.* | head -1)"
echo "scratch=$(ls "$d" | tr "\n" " ")"
echo "tmpdir=$TMPDIR"'
GITOK='git rev-parse --verify HEAD >/dev/null && git status --porcelain >/dev/null && echo gitok'
OWNGIT='git init -q "$TMPDIR/r" && cd "$TMPDIR/r" && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x && git log --oneline | wc -l | tr -d " " | sed "s/^/ownrepo=/"'
CFG="$(jq -nc --arg a "$ISOLATION" --arg b "$FILES" --arg c "$GITOK" --arg d "$OWNGIT" \
  '{checks: [{name: "isolation", run: $a}, {name: "files", run: $b}, {name: "git", run: $c}, {name: "ownrepo", run: $d}]}')"
fx_team_json "$CFG"
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
unset DNW_PROBE_MARK
log="$(clog)"
check "real: the run passes" eq "$(rec $KEY '.status')" pr
check "real: recorded as bwrap" eq "$(rec $KEY '.checks.sandbox')" bwrap
check "real: a check cannot read the dispatcher's environ through /proc" has "$log" 'marks=0'
check "real: only the sandbox's own processes are in /proc" bash -c '[ "$(sed -n "s/^procs=//p" <<<"$1" | head -1)" -lt 15 ]' _ "$log"
check "real: a setsid child does not outlive the gate" waitgone "sleep $CHILD_SLEEP"
check "real: host /tmp sockets are hidden" has "$log" 'tmp=hidden'
if [ -n "$DECOY_RUN" ]; then
  check "real: host /run/user is hidden" has "$log" 'run=hidden'
else
  echo "skip /run/user decoy: not writable"
fi
check "real: the dispatcher's scratch holds only the home and tmp binds" has "$log" 'scratch=home tmp '
check "real: TMPDIR is the per-run directory" has "$log" "tmpdir=$HOST_TMP/team-dispatch."
check "real: git works in the worktree through GIT_DIR" has "$log" 'gitok'
check "real: a check can git init and commit in its own temp dir" has "$log" 'ownrepo=1'
check "real: the ownrepo check passed" eq "$(rec $KEY '.checks.results[] | select(.name == "ownrepo") | .status')" pass
check "real: the comment check ran under bwrap" eq "$(rec $KEY '.checks.results[] | select(.name == "comments") | .status')" pass

echo "-- real bwrap: a check cannot swap the worktree .git"
strict_real_env
fx_team_json '{"checks":[{"name":"swap","run":"printf \"gitdir: /nonexistent\\n\" >.git"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
check "swap: blocked" eq "$(rec $KEY '.status')" blocked
check "swap: the reason names the pointer" has "$(rec $KEY '.reason')" '.git pointer'
check "swap: the PR is told" has "$(pr_comment)" '.git pointer'

echo "-- real bwrap: state and the worktree under /tmp stay readable after /tmp is emptied"
BASE_TMP="$TMP"
TMP="$(mktemp -d /tmp/dnw-bwrap-state.XXXXXX)"
trap 'rm -rf "$TMP" "$BASE_TMP" "$OUTER" "${DECOY_TMP:-}" "${DECOY_RUN:-}"' EXIT
strict_real_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
fx_team_json '{"checks":[{"name":"git","run":"git rev-parse --verify HEAD >/dev/null && echo gitok"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
case "$TEAM_STATE_DIR" in /tmp/*) under_tmp=yes ;; *) under_tmp=no ;; esac
check "tmp state: the state directory is under /tmp" eq "$under_tmp" yes
check "tmp state: the run passes" eq "$(rec $KEY '.status')" pr
check "tmp state: recorded as bwrap" eq "$(rec $KEY '.checks.sandbox')" bwrap
check "tmp state: git still works from the clone's admin directory" has "$(clog)" 'gitok'
check "tmp state: the comment check found its cached checker" eq "$(rec $KEY '.checks.results[] | select(.name == "comments") | .status')" pass
check "tmp state: pre-commit read the default branch config copy" eq "$(rec $KEY '.checks.results[] | select(.name == "pre-commit") | .status')" pass

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
