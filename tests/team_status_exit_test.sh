#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATUS="$REPO/bin/team-status"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

eq() { [ "$1" = "$2" ]; }
jqt() { jq -e "$@" >/dev/null; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME"
RUNS="$TEAM_STATE_DIR/runs"
mkdir -p "$RUNS"

true &
DEAD_PID=$!
wait "$DEAD_PID"

for id in 1 2 3 4 5 6; do
  jq -nc --argjson n "$id" '{repo:"o/x",issue:$n,status:"running",runs:1,started:"2026-12-30T10:00:00Z",ended:null,pr:"",reason:"",worktree:"/w/x"}' >"$RUNS/o__x__$id.json"
  printf '%s\n' "$DEAD_PID" >"$RUNS/o__x__$id.pid"
done
printf '0\n' >"$RUNS/o__x__1.exit"
TZ=UTC touch -t 202612301015.30 "$RUNS/o__x__1.exit"
printf '137\n' >"$RUNS/o__x__2.exit"
: >"$RUNS/o__x__4.exit"
printf 'boom\n' >"$RUNS/o__x__5.exit"
printf '1.5\n' >"$RUNS/o__x__6.exit"

snapshot() { (cd "$TEAM_STATE_DIR" && find . | sort && find . -type f | sort | xargs cat | cksum); }
BEFORE="$(snapshot)"

OUT="$(/bin/bash "$STATUS" --json)"
rec() { jq -c --argjson n "$1" '.[] | select(.issue == $n)' <<<"$OUT"; }

check "exit 0 gives exit_code 0" jqt '.exit_code == 0' <<<"$(rec 1)"
check "exit 0 gives the time the file was written, in UTC" \
  eq "$(jq -r 'if .exited | test("^2026-12-30T10:15:30Z$") then "ok" else .exited end' <<<"$(rec 1)")" ok
check "a crash keeps its exit code" jqt '.exit_code == 137 and (.exited | type == "string")' <<<"$(rec 2)"
check "no exit file is null, not a guess" jqt '.exit_code == null and .exited == null and .alive == false' <<<"$(rec 3)"
check "an empty exit file is null" jqt '.exit_code == null and .exited == null' <<<"$(rec 4)"
check "a text exit file is null" jqt '.exit_code == null and .exited == null' <<<"$(rec 5)"
check "a fractional exit file is null" jqt '.exit_code == null and .exited == null' <<<"$(rec 6)"
check "every record has both fields" jqt 'all(.[]; has("exit_code") and has("exited"))' <<<"$OUT"
check "status writes nothing" eq "$(snapshot)" "$BEFORE"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
