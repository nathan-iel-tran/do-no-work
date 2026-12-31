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
lacks() { ! has "$1" "$2"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TEAM_CONFIG_DIR="$TMP/cfg" TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_CFG
mkdir -p "$HOME" "$TEAM_STATE_DIR/runs"

ago() { jq -rn --argjson t "$(($(date +%s) - $1))" '$t | todate'; }
rec() { printf '%s\n' "$2" >"$TEAM_STATE_DIR/runs/$1.json"; }

rec o__r__1 "$(jq -nc --arg s "$(ago 5400)" --arg e "$(ago 3600)" '{repo:"o/r",issue:1,status:"handoff",runs:2,started:$s,ended:$e,pr:"",reason:"",worktree:"/w/1"}')"
rec o__r__2 "$(jq -nc --arg s "$(ago 5400)" --arg e "$(ago 600)" '{repo:"o/r",issue:2,status:"waiting",runs:1,started:$s,ended:$e,pr:"",reason:"usage limit",worktree:"/w/2",resume_after:"2026-12-30T13:31:00Z",limit_waits:2,limit_wait_max:6}')"
rec o__r__3 "$(jq -nc --arg s "$(ago 5400)" --arg e "$(ago 300)" '{repo:"o/r",issue:3,status:"failed",runs:1,started:$s,ended:$e,pr:"",reason:"claude exit 1",worktree:"/w/3"}')"
rec o__r__4 "$(jq -nc --arg s "$(ago 3000)" '{repo:"o/r",issue:4,status:"running",runs:1,started:$s,ended:null,pr:"",reason:"",worktree:"/w/4"}')"

OUT="$(bash "$STATUS")"
check "waiting is listed after running and before handoff" eq "$(printf '%s\n' "$OUT" | grep -E '^(running|waiting|handoff|failed) ' | awk '{print $1}' | paste -sd' ' -)" "running waiting handoff failed"
line="$(printf '%s\n' "$OUT" | grep -F 'o/r#2')"
check "the line says until when" has "$line" 'waiting until 2026-12-30T13:31:00Z'
check "the line says which wait it is" has "$line" 'wait 2 of 6'
check "the line counts runs" has "$line" 'runs=1'

JSON="$(bash "$STATUS" --json)"
check "--json carries resume_after" eq "$(jq -r '.[] | select(.issue == 2) | .resume_after' <<<"$JSON")" 2026-12-30T13:31:00Z
check "--json carries limit_waits" eq "$(jq -r '.[] | select(.issue == 2) | .limit_waits' <<<"$JSON")" 2

printf '1\n' >"$TEAM_STATE_DIR/runs/o__r__2.exit"
perl -e 'utime 1798636980, 1798636980, $ARGV[0] or die "utime: $!"' "$TEAM_STATE_DIR/runs/o__r__2.exit"
JSON="$(bash "$STATUS" --json)"
check "--json of a waiting run carries exit_code" eq "$(jq -r '.[] | select(.issue == 2) | .exit_code' <<<"$JSON")" 1
check "--json of a waiting run carries exited" eq "$(jq -r '.[] | select(.issue == 2) | .exited' <<<"$JSON")" 2026-12-30T13:23:00Z
check "--json of a waiting run still carries resume_after" eq "$(jq -r '.[] | select(.issue == 2) | .resume_after' <<<"$JSON")" 2026-12-30T13:31:00Z
check "--json of a waiting run without an exit file has null exit_code" eq "$(jq -r '.[] | select(.issue == 5 or .issue == 3) | .exit_code' <<<"$JSON" | sort -u)" null
check "--json of a waiting run is alive false" eq "$(jq -r '.[] | select(.issue == 2) | .alive' <<<"$JSON")" false

rec o__r__5 "$(jq -nc --arg s "$(ago 3000)" '{repo:"o/r",issue:5,status:"waiting",runs:1,started:$s,ended:$s,pr:"",reason:"",worktree:"/w/5"}')"
line="$(bash "$STATUS" | grep -F 'o/r#5')"
check "a waiting record with no times says so" has "$line" 'waiting until ?'
check "a waiting record with no count has no wait part" lacks "$line" '(wait'
rec o__r__6 "$(jq -nc --arg s "$(ago 3000)" '{repo:"o/r",issue:6,status:"waiting",runs:1,started:$s,ended:$s,pr:"",reason:"",worktree:"/w/6",resume_after:"2026-12-30T13:31:00Z",limit_waits:3}')"
check "a count without a maximum shows the count alone" has "$(bash "$STATUS" | grep -F 'o/r#6')" 'waiting until 2026-12-30T13:31:00Z (wait 3)'

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
