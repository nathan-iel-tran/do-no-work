#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- cost ledger and daily budget"

set_sha() {
  mkdir -p "$HOME/.local/state/do-no-work"
  printf '%s\n' "$1" >"$HOME/.local/state/do-no-work/applied"
}
ledger() { cat "$TEAM_STATE_DIR/ledger.ndjson"; }
ledger_lines() { if [ -f "$TEAM_STATE_DIR/ledger.ndjson" ]; then wc -l <"$TEAM_STATE_DIR/ledger.ndjson" | tr -d ' '; else echo 0; fi; }
put_ledger() { printf '{"day":"%s","key":"o__app__9","run":1,"status":"pr","cost_usd":%s,"turns":1,"duration_ms":1,"engine_sha":"x"}\n' "$1" "$2" >>"$TEAM_STATE_DIR/ledger.ndjson"; }
claimed() { has "$(labels_of o/app "$1")" claimed:eng; }

new_env
export FAKE_CLAUDE_MODE=pr FAKE_CLAUDE_COST=0.42
add_pr o/app 34 "$GOOD_BODY"
trusted_issue o/app 1 ready
set_sha aaaa
tick
wait_run o__app__1
tick
check "cost copied: cost" eq "$(rec o__app__1 '.attempts[0].cost_usd')" 0.42
check "cost copied: turns" eq "$(rec o__app__1 '.attempts[0].turns')" 3
check "cost copied: duration" eq "$(rec o__app__1 '.attempts[0].duration_ms')" 1234
check "cost copied: status and run" eq "$(rec o__app__1 '.attempts[0] | "\(.run) \(.status)"')" "1 pr"
check "cost copied: one attempt" eq "$(rec o__app__1 '.attempts | length')" 1
check "ledger: one line" eq "$(ledger_lines)" 1
check "ledger: the line carries the cost and the key" eq "$(ledger | jq -r '"\(.key) \(.cost_usd) \(.turns) \(.engine_sha)"')" "o__app__1 0.42 3 aaaa"
tick
check "a later tick adds no second ledger line" eq "$(ledger_lines)" 1

new_env
export FAKE_CLAUDE_MODE=nores FAKE_CLAUDE_COST=0.5
trusted_issue o/app 1 ready
set_sha aaaa
tick
wait_run o__app__1
tick
unset FAKE_CLAUDE_COST
set_sha bbbb
tick
wait_run o__app__1
tick
check "second attempt: two attempts" eq "$(rec o__app__1 '.attempts | length')" 2
check "second attempt: first keeps its cost" eq "$(rec o__app__1 '.attempts[0].cost_usd')" 0.5
check "second attempt: the new segment has no cost" eq "$(rec o__app__1 '.attempts[1].cost_usd')" 0
check "second attempt: ledger has two lines" eq "$(ledger_lines)" 2

echo "-- the segment of one attempt only"
LOGF="$TMP/seg.log"
printf '== 2026-01-01T00:00:00Z start\n{"type":"result","total_cost_usd":9,"num_turns":4,"duration_ms":77}\n' >"$LOGF"
seg() { bash -c '. "$1"; recovery_cost_of "$2" "$3"' _ "$REPO/bin/team-recovery-lib.sh" "$LOGF" "$1"; }
check "a segment started after the attempt began: its cost" eq "$(seg 2026-01-01T00:00:00Z)" "9 4 77"
check "a segment older than the attempt: zero" eq "$(seg 2026-01-02T00:00:00Z)" "0 0 0"
check "no log: zero" eq "$(bash -c '. "$1"; recovery_cost_of "$2" 2026-01-01T00:00:00Z' _ "$REPO/bin/team-recovery-lib.sh" "$TMP/none.log")" "0 0 0"

for bad in '"total_cost_usd":-1,"num_turns":1,"duration_ms":1' '"total_cost_usd":"x","num_turns":1,"duration_ms":1' '"total_cost_usd":1,"num_turns":-2,"duration_ms":1' '"total_cost_usd":1,"num_turns":1,"duration_ms":true'; do
  printf '== 2026-01-01T00:00:00Z start\n{"type":"result",%s}\n' "$bad" >"$LOGF"
  rc=0
  out="$(seg 2026-01-01T00:00:00Z 2>&1)" || rc=$?
  check "bad cost field ($bad): fails" test "$rc" -ne 0
  check "bad cost field ($bad): says why" has "$out" "not a non-negative number"
done
printf '== 2026-01-01T00:00:00Z start\n{"type":"result","total_cost_usd":2}\n' >"$LOGF"
check "absent turns and duration default to zero" eq "$(seg 2026-01-01T00:00:00Z)" "2 0 0"

echo "-- daily budget"
new_env
export TEAM_TODAY=2026-12-27
cfg '. + {daily_budget_usd: 1}'
mkdir -p "$TEAM_STATE_DIR"
put_ledger 2026-12-27 0.7
put_ledger 2026-12-27 0.5
put_ledger 2026-12-26 50
trusted_issue o/app 1 ready
tick
check "budget reached: exit 0" eq "$RC" 0
check "budget reached: no claim" test "$(labels_of o/app 1)" = ready
check "budget reached: no engineer started" nclaude_is eng 0
check "budget reached: the log says why" has "$ERR" "daily budget reached: 1.2 of 1 USD on 2026-12-27"

new_env
export TEAM_TODAY=2026-12-27
cfg '. + {daily_budget_usd: 1}'
mkdir -p "$TEAM_STATE_DIR"
put_ledger 2026-12-27 0.4
put_ledger 2026-12-26 50
trusted_issue o/app 1 ready
tick
check "under budget: claimed" claimed 1

new_env
export TEAM_TODAY=2026-12-27
mkdir -p "$TEAM_STATE_DIR"
put_ledger 2026-12-27 500
trusted_issue o/app 1 ready
tick
check "no budget set: claimed whatever the ledger holds" claimed 1

new_env
export TEAM_TODAY=2026-12-27
mkdir -p "$TEAM_STATE_DIR"
printf '{"day":"2026-12-27","key":"o__app__1"\n' >"$TEAM_STATE_DIR/ledger.ndjson"
trusted_issue o/app 1 ready
tick
check "no budget set: an unreadable ledger holds nothing back" claimed 1

new_env
export TEAM_TODAY=2026-12-27
cfg '. + {daily_budget_usd: 1, concurrency: 2}'
export FAKE_CLAUDE_MODE=handoff
trusted_issue o/app 1 ready
tick
wait_run o__app__1
cfg '. + {daily_budget_usd: 1, concurrency: 2}'
put_ledger 2026-12-27 5
trusted_issue o/app 2 ready
add_events o/app 2 alice
set_labels o/app 1 claimed:eng
tick
check "budget reached: the handed-off run resumes" eq "$(rec o__app__1 .runs)" 2
check "budget reached: the new issue waits" test "$(labels_of o/app 2)" = ready

echo "-- config key"
for bad in '"x"' -1 true; do
  new_env
  cfg ". + {daily_budget_usd: $bad}"
  tick
  check "daily_budget_usd $bad refused" eq "$RC" 2
  check "daily_budget_usd $bad refused: names the key" has "$ERR" daily_budget_usd
done
new_env
cfg '. + {daily_budget_usd: 2.5}'
tick
check "daily_budget_usd 2.5 accepted" eq "$RC" 0

echo "-- team-status"
new_env
mkdir -p "$TEAM_STATE_DIR/runs"
put_ledger 2026-12-27 0.7
put_ledger 2026-12-27 0.55
put_ledger 2026-12-26 2
OUT="$("$REPO/bin/team-status")"
check "team-status: dollars per day, newest first" has "$OUT" "cost  2026-12-27 \$1.25  2026-12-26 \$2.00"
check "team-status: no budget, no cap shown" lacks "$OUT" "budget"
cfg '. + {daily_budget_usd: 1.5}'
OUT="$("$REPO/bin/team-status")"
check "team-status: the budget follows the cost line" has "$OUT" 'cost  2026-12-27 $1.25  2026-12-26 $2.00  budget $1.5/day'
rm "$TEAM_STATE_DIR/ledger.ndjson"
OUT="$("$REPO/bin/team-status")"
check "team-status: no ledger, no cost line" lacks "$OUT" "cost  "

echo "-- a block before the run starts keeps the earlier attempt"
new_env
export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the old column order?'
trusted_issue o/app 1 ready "Export" "ORIGINAL-BODY"
asked
add_comment o/app 1 alice 'Fresh answer'
set_edited o/app 1 2025-12-31T00:00:00Z
set_issue_text o/app 1 body "REWRITTEN-AFTER-THE-QUESTION"
answered
tick
check "pre-start block: record is blocked" eq "$(rec o__app__1 .status)" blocked
check "pre-start block: one attempt" eq "$(rec o__app__1 '.attempts | length')" 1
check "pre-start block: the question attempt is kept" eq "$(rec o__app__1 '.attempts[0].status')" question
check "pre-start block: one ledger line" eq "$(ledger_lines)" 1

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
