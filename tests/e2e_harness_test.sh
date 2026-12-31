#!/bin/bash
set -euo pipefail
# shellcheck source=tests/e2e_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/e2e_fixture.sh"

gh_rc() { RC=0; OUT="$(gh "$@" 2>"$T/gh.err")" || RC=$?; ERR="$(cat "$T/gh.err")"; }
push_more() {
  printf '%s\n' "$2" >>"$T/w$1/$1.txt"
  git -C "$T/w$1" add -A
  git -C "$T/w$1" commit -q -m "$2"
  git -C "$T/w$1" push -q origin "$1"
}
pushed_branch() {
  git clone -q "$FAKE/remotes/o__app.git" "$T/w$1"
  git -C "$T/w$1" checkout -q -b "$1"
  push_more "$1" "$1"
}
head_of() { jq -r .headRefOid "$FAKE/gh/prs/o__app__$1.json"; }
offline_names() {
  local out
  out="$(e2e_offline 2>&1)" && return 1
  has "$out" "$1"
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
check "pr create: a branch that was never pushed is refused, and the error says so" eq "$RC $ERR" '1 gh: head branch "missing" is not on the remote'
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
check "pass-through: the base fake's failure knob still works" eq "$RC $ERR" '1 gh: HTTP 500'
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
first_head="$(head_of 1)"
push_more hello more
gh_rc pr view https://github.com/o/app/pull/1 --json headRefOid
check "pr view: the head follows a later push to the branch" eq "$(jq -r .headRefOid <<<"$OUT")" "$(git -C "$T/whello" rev-parse HEAD)"
check "pr view: and that is a new sha" test "$(head_of 1)" != "$first_head"
gh_rc pr merge 1 -R o/app --squash --match-head-commit "$first_head"
check "pr merge: the sha from before the push is refused as stale" eq "$RC $ERR" '1 gh: Head branch was modified. Review and try the merge again.'
check "pr merge: and the PR stays open" eq "$(jq -r .state "$FAKE/gh/prs/o__app__1.json")" OPEN
gh_rc pr merge 1 -R o/app --squash --match-head-commit "$(head_of 1)"
check "pr merge: the pinned sha merges" eq "$(jq -r .state "$FAKE/gh/prs/o__app__1.json")" MERGED
merged_head="$(head_of 1)"
push_more hello later
gh_rc pr view https://github.com/o/app/pull/1 --json headRefOid
check "pr view: a merged PR keeps its head after a later push" eq "$(jq -r .headRefOid <<<"$OUT")" "$merged_head"
gh_rc pr view https://github.com/o/app/pull/99 --json headRefOid
check "pr view: an unknown PR reaches the base fake's refusal" eq "$RC $(has "$ERR" 'gh: Could not resolve to a PullRequest' && echo refused)" '1 refused'
gh_rc search prs --merged-at 2026-12-15T00:00:00Z..2026-12-15T23:59:59Z --owner o --json number
check "search prs: finds the merge inside the window" eq "$(jq -r 'map(.number) | join(",")' <<<"$OUT")" 1
gh_rc search prs --merged-at 2026-12-16T00:00:00Z..2026-12-16T23:59:59Z --owner o --json number
check "search prs: finds nothing outside the window" eq "$OUT" '[]'
pushed_branch bye
gh_rc pr create -R o/app --head bye --title t --body b
bye_head="$(head_of 7)"
git --git-dir="$FAKE/remotes/o__app.git" update-ref -d refs/heads/bye
gh_rc pr view https://github.com/o/app/pull/7 --json headRefOid
check "pr view: an open PR whose branch was deleted keeps its last head" eq "$(jq -r .headRefOid <<<"$OUT")" "$bye_head"
check "offline: the world is clean before the unknown verb" e2e_offline
gh_rc frobnicate now
check "unknown verb: exits 99" eq "$RC" 99
check "unknown verb: e2e_offline fails and names the call" offline_names 'unhandled gh call: gh frobnicate now'
check "unknown verb: the base fake says so" has "$ERR" 'fake gh: unhandled'

echo "-- the outage switch"
e2e_world
add_issue o/app 1 ready
check "no outage yet: no fault is counted" eq "$(e2e_nfaults .)" 0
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
gh_rc api rate_limit
check "secondary with a pattern for another verb: rate_limit still answers healthy" eq "$RC $(jq -r .resources.core.remaining <<<"$OUT")" '0 4992'
e2e_api_down http502
gh_rc issue view 1 -R o/app
check "http502: Bad Gateway" has "$ERR" 'HTTP 502'
gh_rc api rate_limit
check "http502: rate_limit fails like every other call" eq "$RC $ERR" '1 gh: HTTP 502: Bad Gateway (https://api.github.com/graphql)'
check "down: the failed calls are logged" eq "$(ncalls 'issue view')" 6
check "down: faults.log holds each refused call with its mode, and no call that was answered" eq "$(e2e_nfaults 'gh issue view 1 -R o/app$') $(e2e_nfaults '^secondary gh issue view ') $(e2e_nfaults '^http502 gh api rate_limit$') $(e2e_nfaults 'gh pr merge') $(e2e_nfaults .)" '6 2 1 0 7'
e2e_api_up
gh_rc issue view 1 -R o/app
check "up: calls succeed again" eq "$RC" 0
check "up: a call that succeeds adds no fault" eq "$(e2e_nfaults .)" 7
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
check "fall-through: with no script the base fake answers with its own PR result" eq "$RC $(jq -r .pr "$T/io/result.json")" "0 $FAKE_PR_URL"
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
check "claim edit knob: the dispatcher abandons the claim" eq "$(labels_of o/app 1) $(e2e_nstarts)" 'ready 0'
check "claim edit knob: the log says so" has "$ERR" 'claim abandoned, edit failed'
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- holds"
e2e_world
e2e_hold 'search issues' board
(tick) &
BGPIDS+=("$!")
check "hold: the call enters the hold" e2e_wait_entered board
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
check "timeout: e2e_offline fails and names the hold and its call" offline_names 'hold never released: hold slow timed out: issue view 1 -R o/app'
SECONDS=0
check "timeout: e2e_wait_entered gives up on a marker that never appears, at the hold bound" eq "$(e2e_wait_entered never || echo gave-up) $([ "$SECONDS" -lt 10 ] && echo inside-the-bound)" 'gave-up inside-the-bound'
export FAKE_E2E_HOLD_SECONDS=5
e2e_hold 'issue view' orphan
(gh issue view 1 -R o/app >/dev/null 2>&1) &
BGPIDS+=("$!")
e2e_wait_entered orphan
rm -rf "$E2E"
RC=0
wait "$!" || RC=$?
check "world removed: a held call exits 96 at once instead of waiting out its bound" eq "$RC" 96
unset FAKE_E2E_HOLD_SECONDS

echo "-- the offline guard"
e2e_world
check "clean world is offline" e2e_offline
RC=0
curl https://example.invalid >/dev/null 2>&1 || RC=$?
check "a curl call to another host fails e2e_offline, which names the URL" offline_names 'curl to another host: https://example.invalid'
e2e_world
RC=0
wget https://example.invalid >/dev/null 2>&1 || RC=$?
check "the wget stub exits 97" eq "$RC" 97
check "a wget call fails e2e_offline, which names the call" offline_names 'network call: wget https://example.invalid'
e2e_world
git -C "$TEAM_CONFIG_DIR" remote set-url origin https://example.invalid/o/team-config.git
check "a remote that is not a local path fails e2e_offline, which names the URL" offline_names 'url = https://example.invalid/o/team-config.git'
e2e_world
printf 'fake gh: unhandled: \n' >"$T/err"
check "an unhandled line in the last tick's stderr fails e2e_offline" offline_names 'unhandled gh call in the last tick: fake gh: unhandled'

echo "-- the assertion helpers"
e2e_world
guard_refuses() { ! e2e_guard '{}' && has "$E2E_DENY" "$1"; }
real_repo="$REPO"
REPO="$T/norepo"
mkdir -p "$(dirname "$(e2e_repo_hook x)")"
printf '#!/bin/bash\necho not-json\n' >"$(e2e_repo_hook team-chief-write-guard.sh)"
check "e2e_guard: guard output that is not JSON counts as a refusal" eq "$(e2e_guard '{}' 2>&1 && echo allowed)" ''
printf '#!/bin/bash\nexit 3\n' >"$(e2e_repo_hook team-chief-write-guard.sh)"
check "e2e_guard: a guard that exits non-zero counts as a refusal" guard_refuses 'the guard hook exited non-zero'
REPO="$real_repo"
check "e2e_denied: a command the guard allows is not reported as denied" eq "$(e2e_denied 'not allowed' 'gh issue view 1 -R o/app' && echo denied)" ''
printf '<<<TEAMDATA-00112233aabbccdd\nbody\nTEAMDATA-00112233aabbccdd>>>\n' >"$T/fenced"
check "e2e_fenced: a file inside the prompt's fence passes" e2e_fenced "$T/fenced" 'between <<<TEAMDATA-00112233aabbccdd and TEAMDATA-00112233aabbccdd>>>'
check "e2e_fenced: another fence in the prompt fails" eq "$(e2e_fenced "$T/fenced" '<<<TEAMDATA-ffffffffffffffff' && echo fenced)" ''
check "e2e_fenced: a prompt that names no fence fails" eq "$(e2e_fenced "$T/fenced" 'no fence here' && echo fenced)" ''
printf '<<<TEAMDATA-00112233aabbccdd\nbody\n' >"$T/fenced"
check "e2e_fenced: a file with no closing fence fails" eq "$(e2e_fenced "$T/fenced" '<<<TEAMDATA-00112233aabbccdd' && echo fenced)" ''
check "offline: no unhandled gh call and no network" e2e_offline
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
