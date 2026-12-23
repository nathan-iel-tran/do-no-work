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
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
export TMPDIR="$TMP/tmp"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME" "$TEAM_CONFIG_DIR" "$TMPDIR"

FAKES="$TMP/fakes"
export FAKE_LOG="$TMP/gh.log"
export FAKE_INVOKED="$TMP/invoked"
mkdir -p "$FAKES"
cat >"$FAKES/gh" <<'FAKE'
#!/bin/bash
echo "gh $*" >>"$FAKE_LOG"
[ "$1 $2" = "search repos" ] || exit 99
owner=""
while [ $# -gt 0 ]; do
  [ "$1" = "--owner" ] && owner="$2"
  shift
done
case "$owner" in
  o) printf '%s\n' '[{"fullName":"o/web","isArchived":false},{"fullName":"o/app","isArchived":false},{"fullName":"o/old","isArchived":true}]' ;;
  big) jq -nc '[range(1000) | {fullName: "big/r\(.)", isArchived: false}]' ;;
  slow) sleep 5; echo '[]' ;;
  bad) echo "HTTP 502" >&2; exit 1 ;;
  *) echo '[]' ;;
esac
FAKE
cat >"$FAKES/claude" <<'FAKE'
#!/bin/bash
echo "claude $*" >>"$FAKE_INVOKED"
exit 99
FAKE
chmod +x "$FAKES/gh" "$FAKES/claude"
export PATH="$FAKES:$PATH"

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

cfg() {
  jq -nc --argjson o "$1" --arg topic "$2" \
    '{owners: $o, allow_repos: ($o | map(. + "/*")), label_actors: ["o"], engine_repo: "o/engine"} + (if $topic == "" then {} else {allow_topic: $topic} end)' \
    >"$TEAM_CONFIG_DIR/config.json"
  : >"$FAKE_LOG"
}

cfg '["o"]' claude-team
run "$STATUS" --scope-json
check "scope-json exits 0 without a state dir" eq "$RC" 0
check "scope-json prints the topic" eq "$(jq -r .topic <<<"$OUT")" claude-team
check "scope-json lists sorted non-archived repos" eq "$(jq -c .repos <<<"$OUT")" '["o/app","o/web"]'
check "scope-json lists the owners" eq "$(jq -c .owners <<<"$OUT")" '["o"]'
check "scope-json is not truncated" eq "$(jq -c '[.truncated, .truncated_owners]' <<<"$OUT")" '[false,[]]'
check "scope-json is one object" eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1
check "scope-json made one search" eq "$(wc -l <"$FAKE_LOG" | tr -d ' ')" 1
check "scope-json wrote no state dir" test ! -e "$TEAM_STATE_DIR"
check "scope-json left no scratch dir" eq "$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')" 0

cfg '["o","big"]' claude-team
run "$STATUS" --scope-json
check "truncated search exits 0" eq "$RC" 0
check "truncated is true" eq "$(jq -c '[.truncated, .truncated_owners]' <<<"$OUT")" '[true,["big"]]'
check "truncated keeps the other owner's repos" eq "$(jq -c .repos <<<"$OUT")" '["o/app","o/web"]'
check "truncated search is searched once per owner" eq "$(wc -l <"$FAKE_LOG" | tr -d ' ')" 2

cfg '["o","bad"]' claude-team
run "$STATUS" --scope-json
check "failed search exits 1" eq "$RC" 1
check "failed search prints nothing on stdout" eq "$OUT" ""
check "failed search names the owner" has "$ERR" "bad"

cfg '["o","slow"]' claude-team
TEAM_STATUS_GH_TIMEOUT=1 run "$STATUS" --scope-json
check "timed out search exits 1" eq "$RC" 1
check "timed out search names the owner and the limit" has "$ERR" "slow: gh search repos timed out after 1s"
check "timed out search leaves no scratch dir" eq "$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')" 0

TEAM_STATUS_GH_TIMEOUT=20 "$STATUS" --scope-json >/dev/null 2>&1 &
pid=$!
sleep 1
kill -TERM "$pid"
wait "$pid" 2>/dev/null || true
check "a killed run leaves no scratch dir" eq "$(find "$TMPDIR" -mindepth 1 | wc -l | tr -d ' ')" 0

cfg '["o"]' ""
run "$STATUS" --scope-json
check "unset topic exits 1" eq "$RC" 1
check "unset topic says why" has "$ERR" "allow_topic is not set"
check "unset topic never calls gh" eq "$(cat "$FAKE_LOG")" ""

cfg '["o"]' claude-team
for other in --json --all --coverage; do
  run "$STATUS" --scope-json "$other"
  check "scope-json with $other exits 2" eq "$RC" 2
done

rm -f "$TEAM_CONFIG_DIR/config.json"
run "$STATUS" --scope-json
check "missing config exits 2" eq "$RC" 2
check "missing config prints nothing on stdout" eq "$OUT" ""

check "claude was never invoked" test ! -e "$FAKE_INVOKED"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
