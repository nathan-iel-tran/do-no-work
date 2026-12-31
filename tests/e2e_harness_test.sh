#!/bin/bash
set -euo pipefail
# shellcheck source=tests/e2e_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/e2e_fixture.sh"

gh_rc() { RC=0; OUT="$(gh "$@" 2>"$T/gh.err")" || RC=$?; ERR="$(cat "$T/gh.err")"; }
pushed_branch() {
  local w="$T/w$1"
  git clone -q "$FAKE/remotes/o__app.git" "$w"
  git -C "$w" checkout -q -b "$1"
  printf '%s\n' "$1" >"$w/$1.txt"
  git -C "$w" add -A
  git -C "$w" commit -q -m "$1"
  git -C "$w" push -q origin "$1"
}
REAL_KEYS='api_error_status duration_api_ms duration_ms fast_mode_disabled_reason fast_mode_state first_content_frame_ms is_error modelUsage num_turns permission_denials queued_turn_count result result_index safety_stops session_id stop_reason subagent_stats subtype terminal_reason time_to_request_ms total_cost_usd ttft_ms ttft_stream_ms type usage uuid'

echo "-- the front gh"
e2e_world
pushed_branch hello
gh_rc pr create -R o/app --head hello --title t --body 'Closes #1'
check "pr create: prints the PR url" eq "$OUT" https://github.com/o/app/pull/1
check "pr create: the record holds the pushed sha, branch and state" eq "$(jq -r '"\(.headRefOid) \(.headRefName) \(.state) \(.isCrossRepository)"' "$FAKE/gh/prs/o__app__1.json")" "$(git -C "$T/whello" rev-parse HEAD) hello OPEN false"
check "pr create: logged exactly once" eq "$(ncalls 'pr create')" 1
gh_rc pr create -R o/app --head missing --title t --body b
check "pr create: a branch that was never pushed is refused" eq "$RC" 1
check "pr create: and writes no record" test ! -e "$FAKE/gh/prs/o__app__2.json"
gh_rc pr diff https://github.com/o/app/pull/1
check "pr diff: computed from the bare remote" has "$OUT" '+hello'
gh_rc issue view 7 -R o/app
check "pass-through: an unknown issue reaches the base fake" eq "$RC" 1
check "pass-through: the base fake logs the call once" eq "$(ncalls 'issue view')" 1
add_issue o/app 5 ready
gh_rc issue view 5 -R o/app --json number --jq .number
check "--jq: applied to a base fake answer" eq "$OUT" 5
touch "$FAKE/gh/edit_fail_o__app__5"
gh_rc issue edit 5 -R o/app --add-label claimed:eng
check "pass-through: the base fake's failure knob still works" eq "$RC" 1
rm "$FAKE/gh/edit_fail_o__app__5"
e2e_actor Bob
gh_rc issue edit 5 -R o/app --add-label ready
check "issue edit ready: a labeled event with the configured actor" eq "$(jq -r '.[-1] | "\(.event) \(.label.name) \(.actor.login)"' "$FAKE/gh/events/o__app__5.json")" 'labeled ready Bob'
gh_rc issue create -R o/app --title Made --body Body
check "issue create: numbers continue after the PR" eq "$OUT" https://github.com/o/app/issues/6
gh_rc pr edit 1 -R o/app --add-label reviewed
check "pr edit: the label lands on the PR record" eq "$(jq -r '.labels | map(.name) | join(",")' "$FAKE/gh/prs/o__app__1.json")" reviewed
gh_rc pr list -R o/app --json number,author
check "pr list: open PRs with their author" eq "$(jq -r 'map("\(.number) \(.author.login)") | join(",")' <<<"$OUT")" '1 fake-eng-app[bot]'
gh_rc repo view o/app --json visibility
check "repo view: the visibility the world holds" eq "$(jq -r .visibility <<<"$OUT")" PUBLIC
gh_rc pr merge 1 -R o/app --squash --match-head-commit deadbeef
check "pr merge: a stale head sha is refused" eq "$RC" 1
gh_rc pr merge 1 -R o/app --squash --match-head-commit "$(jq -r .headRefOid "$FAKE/gh/prs/o__app__1.json")"
check "pr merge: the pinned sha merges" eq "$(jq -r .state "$FAKE/gh/prs/o__app__1.json")" MERGED
gh_rc search prs --merged-at 2026-12-15T00:00:00Z..2026-12-15T23:59:59Z --owner o --json number
check "search prs: finds the merge inside the window" eq "$(jq -r 'map(.number) | join(",")' <<<"$OUT")" 1
gh_rc search prs --merged-at 2026-12-16T00:00:00Z..2026-12-16T23:59:59Z --owner o --json number
check "search prs: finds nothing outside the window" eq "$OUT" '[]'
gh_rc frobnicate now
check "unknown verb: exits 99" eq "$RC" 99
check "unknown verb: e2e_offline fails and names it" denied e2e_offline
check "unknown verb: the base fake says so" has "$ERR" 'fake gh: unhandled'

echo "-- the outage switch"
e2e_world
add_issue o/app 1 ready
for mode in primary secondary http502; do
  e2e_api_down "$mode"
  gh_rc issue view 1 -R o/app
  check "$mode: the call fails" eq "$RC" 1
done
e2e_api_down primary
gh_rc issue view 1 -R o/app
check "primary: HTTP 403 with the rate limit text" has "$ERR" 'API rate limit exceeded for user ID 1'
check "primary: HTTP 403 status" has "$ERR" 'HTTP 403'
gh_rc api rate_limit
check "primary: rate_limit still answers healthy" eq "$(jq -r '"\(.resources.core.remaining) \(.resources.core.limit)"' <<<"$OUT")" '4992 5000'
e2e_api_down secondary 'issue view'
gh_rc issue view 1 -R o/app
check "secondary: names the secondary rate limit" has "$ERR" 'secondary rate limit'
gh_rc search issues --owner o
check "pattern: other verbs still work" eq "$RC" 0
e2e_api_down http502
gh_rc issue view 1 -R o/app
check "http502: Bad Gateway" has "$ERR" 'HTTP 502'
check "down: the failed calls are logged" eq "$(ncalls 'issue view')" 6
e2e_api_up
gh_rc issue view 1 -R o/app
check "up: calls succeed again" eq "$RC" 0
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- the step queue and a real engineer start"
e2e_world
: >"$T/aged"
trusted_issue o/app 1 ready
e2e_queue eng "edit step-ran.txt first"
e2e_queue eng "edit step-ran.txt second"
tick
wait_run o__app__1
check "queued step: ran inside the engineer under env -i" eq "$(cat "$(e2e_work_dir o__app__1)/step-ran.txt")" first
check "queued step: the first start used script 001 and consumed it" test "$(ls "$E2E/script/eng")" = 002
check "queued step: the call is recorded for the probes" claude_started eng
check "accessors: the worktree and run directory" eq "$(e2e_work_dir o__app__1) $(e2e_run_io o__app__1)" "$TEAM_STATE_DIR/worktrees/o__app__1 $TEAM_STATE_DIR/runs/o__app__1.io"
e2e_backdate "$T/aged"
check "backdate: a file older than a day by find -mmin" test -n "$(find "$T/aged" -mmin +1440)"
e2e_queue designer "edit d.txt x"
RC=0
OUT="$(cd "$T" && claude -p --agent designer --mcp-config "$T/m.json" --strict-mcp-config -- prompt </dev/null)" || RC=$?
check "flags: --mcp-config with a queued script does not exit 64" eq "$RC" 0
check "envelope: the key set equals the real runs'" eq "$(jq -r 'keys | join(" ")' <<<"$OUT")" "$REAL_KEYS"
check "queue: the next script is the one queued later" test "$(ls "$E2E/script/eng")" = 002
RC=0
(cd "$(e2e_work_dir o__app__1)" && DNW_TEAM_IO="$T/io" claude -p --agent other -- prompt </dev/null >/dev/null) || RC=$?
check "fall-through: with no script the base fake answers" eq "$RC" 0
e2e_queue other "answer settled"
OUT="$(cd "$T" && claude -p --agent other -- prompt </dev/null)"
check "answer step: the envelope carries the structured decision" eq "$(jq -r '.structured_output.decision' <<<"$OUT")" answer
e2e_queue other "result '{\"status\":\"blocked\"}'"
mkdir -p "$T/io2"
(cd "$T" && DNW_TEAM_IO="$T/io2" claude -p --agent other -- prompt </dev/null >/dev/null)
check "result step: the result file holds the line" eq "$(cat "$T/io2/result.json" 2>/dev/null)" '{"status":"blocked"}'
e2e_queue other "exit 3"
RC=0
(cd "$T" && claude -p --agent other -- prompt </dev/null >/dev/null) || RC=$?
check "exit step: the wrapper exits with the step's code" eq "$RC" 3
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- the base fake's knobs reach the dispatcher through the front gh"
e2e_world
trusted_issue o/app 1 ready
: >"$FAKE/gh/edit_fail_o__app__1"
tick
check "claim edit knob: the tick exits 1" eq "$RC" 1
check "claim edit knob: the dispatcher abandons the claim" eq "$(labels_of o/app 1) $(nclaude eng)" 'ready 0'
check "claim edit knob: the log says so" has "$ERR" 'claim abandoned, edit failed'
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- holds"
e2e_world
e2e_hold 'search issues' board
(tick) &
BGPIDS+=("$!")
e2e_wait_entered board
check "hold: the marker records the call" has "$(cat "$E2E/entered/board")" 'search issues'
check "hold: the tick is still running" kill -0 "$!"
check "hold: the held call is not logged yet" eq "$(ncalls 'search issues')" 0
e2e_release board
wait "$!"
check "release: the tick finished and the call went through" eq "$(ncalls 'search issues')" 1
check "release: the world is still offline" e2e_offline
export FAKE_E2E_HOLD_SECONDS=1
e2e_hold 'issue view' slow
RC=0
gh issue view 1 -R o/app >/dev/null 2>&1 || RC=$?
check "timeout: a hold nobody releases exits 98" eq "$RC" 98
check "timeout: e2e_offline fails" denied e2e_offline
unset FAKE_E2E_HOLD_SECONDS

echo "-- the offline guard"
e2e_world
check "clean world is offline" e2e_offline
curl https://example.invalid >/dev/null 2>&1 || true
check "a curl call to another host fails e2e_offline" denied e2e_offline
e2e_world
wget https://example.invalid >/dev/null 2>&1 || true
check "a wget call fails e2e_offline" denied e2e_offline
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
