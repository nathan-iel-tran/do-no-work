#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

LIMIT_FIXTURE="$REPO/tests/fixtures/team-usage-limit.json"

limit_json() { jq -c --arg r "$1" '.result = "You'"'"'ve hit your 5-hour limit · " + $r + " · out of usage credits"' "$LIMIT_FIXTURE"; }
iso_epoch() { perl -MTime::Local -e '$ARGV[0] =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)Z$/ or die "bad time"; print timegm($6, $5, $4, $3, $2 - 1, $1)' "$1"; }
epoch_iso() { perl -MPOSIX -e 'print strftime("%Y-%m-%dT%H:%M:%SZ", gmtime($ARGV[0]))' "$1"; }
set_mtime() { perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1] or die "utime: $!"' "$1" "$2"; }
utc_clock() { perl -e 'my @t = gmtime($ARGV[0]); my $h = $t[2] % 12; $h = 12 if $h == 0; printf "%d:%02d%s", $h, $t[1], ($t[2] < 12 ? "am" : "pm")' "$1"; }
release_slot() { rm -f "$TEAM_STATE_DIR/runs/o__app__9.pid" "$TEAM_STATE_DIR/runs/o__app__9.json"; }
due() {
  jq -c --arg n "${1:-}" '.resume_after = "2020-01-01T00:00:00Z" | if $n != "" then .limit_waits = ($n | tonumber) else . end' "$TEAM_STATE_DIR/runs/o__app__1.json" >"$TEAM_STATE_DIR/runs/o__app__1.json.tmp"
  mv "$TEAM_STATE_DIR/runs/o__app__1.json.tmp" "$TEAM_STATE_DIR/runs/o__app__1.json"
}

start_limited() {
  new_env
  export FAKE_CLAUDE_MODE=rawout FAKE_CLAUDE_EXIT=1 FAKE_STDOUT="$1"
  trusted_issue o/app 1 ready
  tick
  wait_run o__app__1
  printf 'half done\n' >"$(wt1)/work.txt"
}

limited() {
  start_limited "$(limit_json "$1")"
  set_mtime "$(iso_epoch "$2")" "$TEAM_STATE_DIR/runs/o__app__1.exit"
  live_run o/app 9
  tick
}

reset_case() {
  local name="$1" text="$2" anchor="$3" want="$4"
  limited "$text" "$anchor"
  check "$name: waiting" eq "$(rec o__app__1 .status)" waiting
  check "$name: resume_after" eq "$(rec o__app__1 .resume_after)" "$want"
  check "$name: one wait counted" eq "$(rec o__app__1 .limit_waits)" 1
}

echo "-- the real result shape: a wait that keeps the claim, the worktree and the work"
limited "resets 12:30am (Australia/Sydney)" 2026-12-30T13:23:00Z
check "waiting, not failed" eq "$(rec o__app__1 .status)" waiting
check "resume_after is the Sydney reset plus a minute" eq "$(rec o__app__1 .resume_after)" 2026-12-30T13:31:00Z
check "one wait counted" eq "$(rec o__app__1 .limit_waits)" 1
check "the claim stays" eq "$(labels_of o/app 1)" claimed:eng
check "no comment is posted" eq "$(comments | wc -l | tr -d ' ')" 0
check "the worktree is untouched" test -f "$(wt1)/work.txt"
check "the worktree was not removed" test ! -s "$FAKE/swr.calls"
check "the tick says it is waiting" has "$ERR" 'waiting until 2026-12-30T13:31:00Z'
check "the tick exits 0" eq "$RC" 0
check "no engineer started while the slot is held" nclaude_is eng 1

echo "-- zones, noon and midnight, daylight saving"
reset_case "UTC 3pm" "resets 3pm (UTC)" 2026-12-30T14:00:00Z 2026-12-30T15:01:00Z
reset_case "UTC 12pm is noon" "resets 12pm (UTC)" 2026-12-30T11:30:00Z 2026-12-30T12:01:00Z
reset_case "UTC 12am is midnight, next day" "resets 12am (UTC)" 2026-12-30T23:30:00Z 2026-12-31T00:01:00Z
reset_case "New York winter" "resets 8:15pm (America/New_York)" 2026-12-31T00:00:00Z 2026-12-31T01:16:00Z
reset_case "New York summer" "resets 8:15pm (America/New_York)" 2026-06-30T23:00:00Z 2026-07-01T00:16:00Z
reset_case "exactly 6 hours is usable" "resets 7pm (UTC)" 2026-12-30T13:00:00Z 2026-12-30T19:01:00Z

echo "-- a reset time that cannot be used gets the fixed hour"
reset_case "no time in the text" "try later" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "another form" "resets Jan 2, 3pm (UTC)" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "unknown zone" "resets 3pm (Mars/Olympus)" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "zone that climbs out of the database" "resets 3pm (../../etc/hosts)" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "hour out of range" "resets 13pm (UTC)" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "minute out of range" "resets 3:75pm (UTC)" 2026-12-30T13:23:00Z 2026-12-30T14:23:00Z
reset_case "already past" "resets 2pm (UTC)" 2026-12-30T15:00:00Z 2026-12-30T16:00:00Z
reset_case "too far off" "resets 11pm (UTC)" 2026-12-30T13:00:00Z 2026-12-30T14:00:00Z

echo "-- only the CLI's own final result starts a wait"
forge() {
  local name="$1" out="$2"
  start_limited "$out"
  tick
  check "$name: failed" eq "$(rec o__app__1 .status)" failed
  check "$name: reason is the exit code" eq "$(rec o__app__1 .reason)" "claude exit 1"
  check "$name: needs-human" has "$(labels_of o/app 1)" needs-human
  check "$name: claimed:eng removed" lacks "$(labels_of o/app 1)" claimed:eng
}
forge "a success result quoting the limit" '{"type":"result","subtype":"success","is_error":false,"result":"You'"'"'ve hit your 5-hour limit · resets 3pm (UTC)"}'
forge "plain text from the engineer" "You've hit your 5-hour limit · resets 3pm (UTC)"
forge "an error that is another api error" "$(limit_json "resets 3pm (UTC)" | jq -c '.api_error = "overloaded"')"
forge "a limit error with another status" "$(limit_json "resets 3pm (UTC)" | jq -c '.api_error_status = 500')"
forge "a limit error that is not a result object" "$(limit_json "resets 3pm (UTC)" | jq -c '.type = "assistant"')"
forge "a limit object followed by a different final result" "$(limit_json "resets 3pm (UTC)")
"'{"type":"result","subtype":"success","is_error":true,"api_error":"other","result":"boom"}'
forge "a limit object followed by engineer text" "$(limit_json "resets 3pm (UTC)")
done, the PR is open"

new_env
export FAKE_CLAUDE_MODE=rawout FAKE_CLAUDE_EXIT=1 FAKE_STDOUT="no output of interest"
trusted_issue o/app 1 ready "Limit text" "You've hit your 5-hour limit · resets 3pm (UTC)"
tick
wait_run o__app__1
tick
check "limit text in the issue: failed" eq "$(rec o__app__1 .status)" failed
check "limit text in the issue: reason is the exit code" eq "$(rec o__app__1 .reason)" "claude exit 1"

start_limited "$(limit_json "resets 3pm (UTC)")"
printf '{"status":"blocked","reason":"denied: Bash(docker:*)"}\n' >"$(io1)/result.json"
tick
check "a result file from the engineer means no wait" eq "$(rec o__app__1 .status)" failed
check "a result file from the engineer: handled as before" eq "$(rec o__app__1 .reason)" "claude exit 1"

echo "-- a clean exit with the limit line and no result file waits too"
new_env
FAKE_STDOUT="$(limit_json "resets 3pm (UTC)")"
export FAKE_CLAUDE_MODE=rawout FAKE_STDOUT
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "exit 0: waiting" eq "$(rec o__app__1 .status)" waiting

echo "-- not before the reset, then the worktree resumes"
new_env
target=$(($(date +%s) / 60 * 60 + 10800))
FAKE_STDOUT="$(limit_json "resets $(utc_clock "$target") (UTC)")"
export FAKE_CLAUDE_MODE=rawout FAKE_CLAUDE_EXIT=1 FAKE_STDOUT
trusted_issue o/app 1 ready
tick
wait_run o__app__1
printf 'half done\n' >"$(wt1)/work.txt"
tick
check "reset three hours ahead: waiting" eq "$(rec o__app__1 .status)" waiting
check "resume_after is the reset plus a minute" eq "$(rec o__app__1 .resume_after)" "$(epoch_iso $((target + 60)))"
tick
tick
check "two more ticks before the reset start nothing" nclaude_is eng 1
check "still waiting" eq "$(rec o__app__1 .status)" waiting
check "the claim is still there" eq "$(labels_of o/app 1)" claimed:eng
tick --dry-run
check "dry run before the reset lists nothing" lacks "$OUT" 'would resume'
due ""
tick --dry-run
check "dry run after the reset lists the resume" has "$OUT" 'would resume o/app#1'
check "dry run leaves the record waiting" eq "$(rec o__app__1 .status)" waiting
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
tick
check "after the reset the engineer starts again" wait_for nclaude_is eng 2
check "the work is still in the worktree" test -f "$(wt1)/work.txt"
check "the worktree was not removed" test ! -s "$FAKE/swr.calls"
check "the prompt says the worktree is kept" has "$(cat "$FAKE"/claude/calls/eng.*.prompt)" 'left its commits'
check "the record is running" eq "$(rec o__app__1 .status)" running
check "the old resume time is gone" eq "$(rec o__app__1 '.resume_after // "none"')" none
check "the wait count stays" eq "$(rec o__app__1 .limit_waits)" 1
check "the claim stays" eq "$(labels_of o/app 1)" claimed:eng
check "no comment was posted" eq "$(comments | wc -l | tr -d ' ')" 0

echo "-- a host that slept past the reset resumes on its first tick"
start_limited "$(limit_json "resets 12:30am (Australia/Sydney)")"
set_mtime "$(iso_epoch 2026-12-30T13:23:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
tick
check "the same tick finalises and resumes" wait_for nclaude_is eng 2
check "slept: the work is still there" test -f "$(wt1)/work.txt"
check "slept: one wait counted" eq "$(rec o__app__1 .limit_waits)" 1

echo "-- two ticks at once start one engineer"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
due ""
sleep 300 &
holder=$!
BGPIDS+=("$holder")
mkdir "$TEAM_STATE_DIR/lock"
printf '%s\n' "$holder" >"$TEAM_STATE_DIR/lock/pid"
tick
check "a tick that meets a held lock exits 3" eq "$RC" 3
check "a tick that meets a held lock starts nothing" nclaude_is eng 1
check "a tick that meets a held lock leaves the record waiting" eq "$(rec o__app__1 .status)" waiting
rm -rf "$TEAM_STATE_DIR/lock"
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
export FAKE_CLAUDE_MODE=sleep
tick
check "the tick that holds the lock starts the engineer" wait_for nclaude_is eng 2
check "the run count is 2" eq "$(rec o__app__1 .runs)" 2
tick
tick
check "later ticks start no second engineer" nclaude_is eng 2
check "the record is running" eq "$(rec o__app__1 .status)" running
check "the run count stays 2" eq "$(rec o__app__1 .runs)" 2

echo "-- the bound on waits"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
due 5
tick
wait_for nclaude_is eng 2
wait_run o__app__1
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
live_run o/app 9
tick
check "the 6th wait is still a wait" eq "$(rec o__app__1 .status)" waiting
check "six waits counted" eq "$(rec o__app__1 .limit_waits)" 6
release_slot
due ""
tick
wait_for nclaude_is eng 3
wait_run o__app__1
tick
check "the 7th limit is failed" eq "$(rec o__app__1 .status)" failed
check "the reason names the usage limit" has "$(rec o__app__1 .reason)" 'usage limit'
check "needs-human is added" has "$(labels_of o/app 1)" needs-human
check "claimed:eng is removed" lacks "$(labels_of o/app 1)" claimed:eng
check "a comment is posted" has "$(comments)" 'usage limit'
tick
check "a failed run is not started again" nclaude_is eng 3

echo "-- a waiting run whose issue was handed to a person is not resumed"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
due ""
set_labels o/app 1 claimed:eng,needs-human
tick
check "needs-human: not resumed" nclaude_is eng 1
check "needs-human: skip logged" has "$ERR" 'not resumed'

echo "-- a new run from ready starts the count again"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
jq -c '.status = "failed" | .limit_waits = 4 | del(.resume_after)' "$TEAM_STATE_DIR/runs/o__app__1.json" >"$T/rec.json"
mv "$T/rec.json" "$TEAM_STATE_DIR/runs/o__app__1.json"
set_labels o/app 1 ready
add_events o/app 1 alice
tick
check "ready again: engineer started" wait_for nclaude_is eng 2
check "ready again: the count starts over" eq "$(rec o__app__1 '.limit_waits // "none"')" none

echo "-- relabelling a waiting issue ready keeps the work"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
set_labels o/app 1 ready
add_events o/app 1 alice
tick
check "relabelled: engineer started" wait_for nclaude_is eng 2
check "relabelled: the work is still there" test -f "$(wt1)/work.txt"
check "relabelled: the worktree was not removed" test ! -s "$FAKE/swr.calls"
check "relabelled: the prompt says the worktree is kept" has "$(cat "$FAKE"/claude/calls/eng.*.prompt)" 'left its commits'

answered_then_limited() {
  new_env
  export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the order?'
  trusted_issue o/app 1 ready
  asked
  add_comment o/app 1 alice 'Keep it.'
  answered
  FAKE_STDOUT="$(limit_json "resets 3pm (UTC)")"
  export FAKE_CLAUDE_MODE=rawout FAKE_CLAUDE_EXIT=1 FAKE_STDOUT
  tick
  wait_run o__app__1
  set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
  live_run o/app 9
  tick
}

echo "-- a limit during an answered resume keeps the answer for the next resume"
answered_then_limited
check "answered then limited: waiting" eq "$(rec o__app__1 .status)" waiting
release_slot
due ""
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
printf 'ORIGINAL\n' >"$T/canary"
ln -sf "$T/canary" "$(io1)/answer.md"
tick
check "answered then limited: the engineer started again" wait_for nclaude_is eng 3
resumed="$(grep -lF 'Then read' "$FAKE"/claude/calls/eng.*.prompt | head -1)"
afence="$(sed -n 's/.*between the line <<<\(TEAMDATA-[0-9a-f]*\) and.*/\1/p' "$resumed" | head -1)"
check "answered then limited: the prompt names HANDOFF.md and answer.md" has "$(cat "$resumed")" "Read $(io1)/HANDOFF.md first"
check "answered then limited: answer.md carries the answer" grep -qF 'Keep it.' "$(io1)/answer.md"
check "answered then limited: answer.md opens with the new prompt's fence" eq "$(head -1 "$(io1)/answer.md")" "<<<$afence"
check "answered then limited: the question count is unchanged" eq "$(rec o__app__1 .questions)" 1
check "answered then limited: a symlink planted at answer.md is replaced, not written through" eq "$(cat "$T/canary")" ORIGINAL
check "answered then limited: the kept answer is in the state directory" test -f "$TEAM_STATE_DIR/runs/o__app__1.answer"

echo "-- a fresh run after a kept answer does not reuse it"
answered_then_limited
kept="$TEAM_STATE_DIR/runs/o__app__1.answer"
check "fresh run setup: the answer is kept while waiting" test -f "$kept"
printf 'half done\n' >"$(wt1)/work.txt"
release_slot
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
set_labels o/app 1 ready
add_events o/app 1 alice
tick
check "fresh run: the engineer started" wait_for nclaude_is eng 3
check "fresh run: the kept answer is gone" test ! -e "$kept"
kept_prompt() { grep -lF 'left its commits' "$FAKE"/claude/calls/eng.*.prompt || true; }
has_kept_prompt() { [ -n "$(kept_prompt)" ]; }
wait_for has_kept_prompt
fresh="$(kept_prompt)"
check "fresh run: one prompt says the worktree is kept" eq "$(printf '%s\n' "$fresh" | wc -l | tr -d ' ')" 1
check "fresh run: the prompt does not point at an answer" lacks "$(cat "$fresh")" 'Then read'
check "fresh run: answer.md is absent" test ! -e "$(io1)/answer.md"

echo "-- gc drops a kept answer"
answered_then_limited
check "gc setup: the answer is kept while waiting" test -f "$TEAM_STATE_DIR/runs/o__app__1.answer"
set_issue_state o/app 1 CLOSED
tick --gc
check "gc: the record is dropped" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"
check "gc: the kept answer is dropped" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.answer"

if [ "$(id -u)" -ne 0 ]; then
  echo "-- an answer that cannot be kept fails the run"
  new_env
  export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the order?'
  trusted_issue o/app 1 ready
  asked
  add_comment o/app 1 alice 'Keep it.'
  answered
  printf 'old\n' >"$TEAM_STATE_DIR/runs/o__app__1.answer"
  chmod 444 "$TEAM_STATE_DIR/runs/o__app__1.answer"
  tick
  check "unkept answer: failed" eq "$(rec o__app__1 .status)" failed
  check "unkept answer: the reason says so" has "$(rec o__app__1 .reason)" 'cannot keep the answer text'
  check "unkept answer: needs-human" has "$(labels_of o/app 1)" needs-human
fi

echo "-- branches that fall back to today's behaviour or the safe wait"
start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
rm -f "$TEAM_STATE_DIR/runs/o__app__1.log"
tick
check "no run log: failed as before" eq "$(rec o__app__1 .status)" failed
check "no run log: reason is the exit code" eq "$(rec o__app__1 .reason)" "claude exit 1"

REAL_PERL="$(command -v perl)"
fake_perl() {
  printf '#!/bin/bash\ncase "$*" in *%s*) %s ;; esac\nexec "%s" "$@"\n' "$1" "$2" "$REAL_PERL" >"$FAKEBIN/perl"
  chmod +x "$FAKEBIN/perl"
}
start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
fake_perl tzset 'echo oops; exit 0'
live_run o/app 9
tick
rm -f "$FAKEBIN/perl"
check "a reset time that is not a number: safe wait" eq "$(rec o__app__1 .resume_after)" 2026-12-30T14:00:00Z

start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
fake_perl tzset 'exit 1'
live_run o/app 9
tick
rm -f "$FAKEBIN/perl"
check "a reset computation that fails: safe wait" eq "$(rec o__app__1 .resume_after)" 2026-12-30T14:00:00Z

start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
fake_perl stat 'echo notanumber; exit 0'
tick
rm -f "$FAKEBIN/perl"
check "an exit time that is not a number: failed as before" eq "$(rec o__app__1 .status)" failed

start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
: >"$TEAM_STATE_DIR/runs/o__app__1.log"
tick
check "an empty run log: failed as before" eq "$(rec o__app__1 .status)" failed
check "an empty run log: reason is the exit code" eq "$(rec o__app__1 .reason)" "claude exit 1"

start_limited "$(limit_json "resets 3pm (UTC)")"
set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
fake_perl stat 'exit 1'
tick
rm -f "$FAKEBIN/perl"
check "an exit time that cannot be read: failed as before" eq "$(rec o__app__1 .status)" failed
check "an exit time that cannot be read: reason is the exit code" eq "$(rec o__app__1 .reason)" "claude exit 1"

if [ "$(id -u)" -ne 0 ]; then
  start_limited "$(limit_json "resets 3pm (UTC)")"
  set_mtime "$(iso_epoch 2026-12-30T13:00:00Z)" "$TEAM_STATE_DIR/runs/o__app__1.exit"
  chmod 555 "$TEAM_STATE_DIR/runs"
  tick
  chmod 755 "$TEAM_STATE_DIR/runs"
  check "a record that cannot be written: the wait is not recorded" eq "$(rec o__app__1 .status)" running
  check "a record that cannot be written: the error is logged" has "$ERR" 'cannot record the usage limit wait'
fi

echo "-- a waiting record with no readable resume time is due at once"
limited "resets 3pm (UTC)" 2026-12-30T13:00:00Z
release_slot
unset FAKE_CLAUDE_MODE FAKE_STDOUT FAKE_CLAUDE_EXIT
jq -c 'del(.resume_after)' "$TEAM_STATE_DIR/runs/o__app__1.json" >"$T/rec.json"
mv "$T/rec.json" "$TEAM_STATE_DIR/runs/o__app__1.json"
tick
check "no resume time: resumed" wait_for nclaude_is eng 2

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
