#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- reap on exit"

export TEAM_REAP_HANDOFF_DELAY=1
labelled() { has "$(labels_of "$1" "$2")" "$3"; }
finalised() { [ "$(rec "$1" .status)" != running ]; }

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
start="$(date +%s)"
tick
check "first tick starts the run" eq "$RC" 0
check "a run that exits is finalised with no further tick" wait_for finalised o__app__1
elapsed=$(($(date +%s) - start))
check "finalised within seconds, not a timer interval" test "$elapsed" -lt 20
check "finalised record is pr" eq "$(rec o__app__1 .status)" pr
check "finalised record has the PR url" eq "$(rec o__app__1 .pr)" "https://github.com/o/app/pull/34"
check "pid file removed by the kicked tick" wait_for test ! -e "$TEAM_STATE_DIR/runs/o__app__1.pid"
check "a successful kick logs no failure" test "$(grep -c 'reap kick' "$TEAM_STATE_DIR/runs/o__app__1.log" || true)" -eq 0

for mode in pr prspaced; do
  new_env
  export TEAM_REAP_HANDOFF_DELAY=60
  cfg '. + {reap_on_exit: true}'
  trusted_issue o/app 1 ready
  add_pr o/app 34 "$GOOD_BODY"
  export FAKE_CLAUDE_MODE=$mode
  start="$(date +%s)"
  tick
  check "$mode result: finalised as pr without waiting out the handoff delay" eq "$(wait_for finalised o__app__1 && rec o__app__1 .status)" pr
  check "$mode result: finalised within seconds despite a 60 s handoff delay" test "$(($(date +%s) - start))" -lt 30
done
export TEAM_REAP_HANDOFF_DELAY=1
unset FAKE_CLAUDE_MODE

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
export FAKE_CLAUDE_MODE=blocked FAKE_REASON='denied: Bash(docker:*)'
tick
check "a blocked run is finalised by the kick" wait_for finalised o__app__1
check "blocked reason kept" eq "$(rec o__app__1 .reason)" 'denied: Bash(docker:*)'
check "blocked run gets needs-human" wait_for labelled o/app 1 needs-human

new_env
export TEAM_REAP_HANDOFF_DELAY=600
trusted_issue o/app 1 ready
cfg '. + {concurrency: 2, reap_on_exit: true}'
export FAKE_CLAUDE_MODE=handoff
tick
wait_run o__app__1
sleep 3
check "a handoff is not resumed at once, so a run that hands off at once cannot loop" eq "$(rec o__app__1 .runs)" 1
export TEAM_REAP_HANDOFF_DELAY=1

new_env
export TEAM_REAP_HANDOFF_DELAY=600
cfg '. + {concurrency: 1, reap_on_exit: true}'
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
export FAKE_CLAUDE_EXIT=1
tick
wait_run o__app__1
sleep 3
check "a failing run does not cascade into the next claim at once" nclaude_is eng 1
check "a failing run is left for the delayed kick" eq "$(rec o__app__1 .status)" running
unset FAKE_CLAUDE_EXIT
export TEAM_REAP_HANDOFF_DELAY=1

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
export FAKE_CLAUDE_MODE=sleep
tick
wait_for test -s "$FAKE/claude/sleep.pid"
mkdir "$TEAM_STATE_DIR/lock"
printf '%s\n' "$$" >"$TEAM_STATE_DIR/lock/pid"
export FAKE_CLAUDE_MODE=pr
kill "$(cat "$FAKE/claude/sleep.pid")"
sleep 3
check "a held lock keeps the kick from running a second tick" eq "$(rec o__app__1 .status)" running
rm -rf "$TEAM_STATE_DIR/lock"
check "the kick retries and finalises once the lock is free" eq "$(wait_for finalised o__app__1 && rec o__app__1 .status)" failed

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
export FAKE_CLAUDE_MODE=sleep
tick
wait_for test -s "$FAKE/claude/sleep.pid"
check "a live run is not finalised early" eq "$(rec o__app__1 .status)" running
kill "$(cat "$FAKE/claude/sleep.pid")"
check "the run is finalised once it exits" wait_for finalised o__app__1

new_env
cfg '. + {concurrency: 2, reap_on_exit: true}'
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
add_pr o/app 34 "$GOOD_BODY"
tick --once o/app#1
check "--once starts the one run" wait_for nclaude_is eng 1
wait_run o__app__1
sleep 3
check "--once leaves the run for the next tick" eq "$(rec o__app__1 .status)" running
check "--once does not claim another issue" nclaude_is eng 1

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
export FAKE_CLAUDE_MODE=sleep
tick
wait_for test -s "$FAKE/claude/sleep.pid"
watcher_gone() { ! pgrep -f "$TEAM_STATE_DIR/runs/o__app__1.exit" >/dev/null; }
check "a watcher is waiting on the live run" eval '! watcher_gone'
kill -9 "$(cat "$TEAM_STATE_DIR/runs/o__app__1.pid")"
kill "$(cat "$FAKE/claude/sleep.pid")" 2>/dev/null || :
check "the watcher exits when the run dies without an exit file" wait_for watcher_gone
check "a dead run with no exit file is left for the timer" eq "$(rec o__app__1 .status)" running

new_env
export TEAM_REAP_KICK_TRIES=2 TEAM_REAP_KICK_WAIT=1
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
export FAKE_CLAUDE_MODE=sleep
tick
wait_for test -s "$FAKE/claude/sleep.pid"
mkdir "$TEAM_STATE_DIR/lock"
printf '%s\n' "$$" >"$TEAM_STATE_DIR/lock/pid"
kill "$(cat "$FAKE/claude/sleep.pid")"
logged_give_up() { grep -q 'reap kick gave up' "$TEAM_STATE_DIR/runs/o__app__1.log"; }
check "a watcher that cannot get the lock logs that it gave up" wait_for logged_give_up
check "the run stays for the timer after giving up" eq "$(rec o__app__1 .status)" running
rm -rf "$TEAM_STATE_DIR/lock"
unset TEAM_REAP_KICK_TRIES TEAM_REAP_KICK_WAIT

new_env
cfg '. + {reap_on_exit: true}'
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
export FAKE_CLAUDE_MODE=sleep
tick
wait_for test -s "$FAKE/claude/sleep.pid"
printf '{broken' >"$TEAM_CONFIG_DIR/config.json"
kill "$(cat "$FAKE/claude/sleep.pid")"
logged_failed() { grep -q 'reap kick failed' "$TEAM_STATE_DIR/runs/o__app__1.log"; }
check "a tick that cannot run is logged in the run log" wait_for logged_failed

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
sleep 3
check "reap_on_exit false leaves the run for the next tick" eq "$(rec o__app__1 .status)" running
tick
check "the next tick still finalises it" eq "$(rec o__app__1 .status)" pr

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
