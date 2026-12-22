#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

URL="https://github.com/o/app/pull/34"

echo "-- review"
new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'jobs:\n  review:\n    uses: o/ci/.github/workflows/claude-review.yml@v1\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
check "CI review caller: record pr" eq "$(rec o__app__1 .status)" pr
check "CI review caller: no reviewer agent" eq "$(nclaude reviewer)" 0
check "CI review caller: no PR comment" eq "$(ncalls 'pr comment')" 0
check "CI review caller: only the claim edited labels" eq "$(ncalls 'issue edit')" 1
check "CI review caller: only the claim created a label" eq "$(ncalls 'label create')" 1

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "no review.yml: record pr" eq "$(rec o__app__1 .status)" pr
check "no review.yml: reviewer agent runs once" wait_for nclaude_is reviewer 1
check "no review.yml: one PR comment" eq "$(ncalls 'pr comment')" 1
check "no review.yml: comment is headed team reviewer" has "$(comments | grep '^PR')" 'team reviewer'
check "no review.yml: comment carries the review" has "$(comments | grep '^PR')" 'VERDICT: PASS'
check "no review.yml: comment is on the PR" has "$(comments | grep '^PR')" "PR $URL"
check "no review.yml: no label edit beyond the claim" eq "$(ncalls 'issue edit')" 1
check "no review.yml: no label created beyond the claim" eq "$(ncalls 'label create')" 1
rargs="$(claude_file reviewer args)"
rprompt="$(cat "$(claude_file reviewer prompt)")"
rstdin="$(claude_file reviewer stdin)"
arg_after() { grep -x -A1 -- "$1" "$2" | tail -n 1; }
check "reviewer argv: -p --agent reviewer" grep -qx -- 'reviewer' "$rargs"
check "reviewer argv: no tools" eq "$(arg_after --tools "$rargs")" ""
check "reviewer argv: no setting sources" eq "$(arg_after --setting-sources "$rargs")" ""
check "reviewer argv: strict MCP, no MCP config" bash -c 'grep -qx -- --strict-mcp-config "$1" && ! grep -qx -- --mcp-config "$1"' _ "$rargs"
check "reviewer argv: dontAsk" eq "$(arg_after --permission-mode "$rargs")" dontAsk
check "reviewer argv: no allowed tools and no added directory" bash -c '! grep -qE -- "^--(allowedTools|allowed-tools|add-dir)" "$1"' _ "$rargs"
check "reviewer argv: a script-written settings file and agents file" bash -c 'grep -qx -- --settings "$1" && grep -qx -- --agents "$1"' _ "$rargs"
check "reviewer settings: hooks off" jq -e '. == {disableAllHooks: true}' "$(claude_file reviewer settings)"
check "reviewer agents: the card, without its tools" jq -e '.reviewer | (has("tools") | not) and (.prompt | contains("You review a diff"))' "$(claude_file reviewer agents)"
check "reviewer argv: the settings file is not in the working directory" bash -c 'f="$(grep -x -A1 -- --settings "$1" | tail -n 1)"; case "$f" in "$(cat "$2")"/*) exit 1 ;; esac; exit 0' _ "$rargs" "$(claude_file reviewer cwd)"
check "reviewer argv: prompt is the positional after --" grep -qx -- '--' "$rargs"
check "reviewer prompt: diff text not in the prompt" lacks "$rprompt" 'reviewme'
check "reviewer prompt: says the diff is untrusted data" has "$rprompt" 'untrusted data'
check "reviewer prompt: says the diff is on standard input and there are no tools" bash -c 'p="$1"; [[ "$p" == *"standard input"* && "$p" == *"no tools"* ]]' _ "$rprompt"
check "reviewer prompt: names no file" lacks "$rprompt" 'review-input.md'
check "reviewer stdin: holds the fenced diff" grep -qF 'reviewme' "$rstdin"
rfence="$(sed -n 's/.*<<<\(TEAMDATA-[0-9a-f]*\).*/\1/p' <<<"$rprompt" | head -1)"
check "reviewer stdin: fenced with the prompt's fence" eq "$(head -1 "$rstdin")" "<<<$rfence"
check "reviewer: no review file is left in the run directory" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.io/review-input.md"
check "reviewer runs in a scratch directory, not the worktree" bash -c 'c="$(cat "$1")"; [ "$c" != "$2" ] && case "$c" in "$3"/*) exit 0 ;; esac; exit 1' _ "$(claude_file reviewer cwd)" "$(cd "$TEAM_STATE_DIR/worktrees/o__app__1" && pwd -P)" "$(cd "$TMPDIR" && pwd -P)"
eargs="$(claude_file eng args)"
check "engineer argv is unchanged: user settings still load, no agents file" bash -c '! grep -qE -- "^--(setting-sources|agents)$" "$1"' _ "$eargs"

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'jobs:\n  lint:\n    uses: o/ci/.github/workflows/lint.yml@v1\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
check "review.yml without claude-review.yml: reviewer runs" wait_for nclaude_is reviewer 1

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
: >"$FAKE/gh/contents_fail"
tick
wait_run o__app__1
tick
check "contents API error: record still pr" eq "$(rec o__app__1 .status)" pr
check "contents API error: no reviewer guess" eq "$(nclaude reviewer)" 0
check "contents API error: tick exits 1" eq "$RC" 1

new_env
export FAKE_REVIEWER_EXIT=1
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "reviewer failure: no comment posted" eq "$(ncalls 'pr comment')" 0
check "reviewer failure: record still pr" eq "$(rec o__app__1 .status)" pr
check "reviewer failure: tick exits 1" eq "$RC" 1

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
: >"$FAKE/gh/prcomment_fail"
tick
wait_run o__app__1
tick
check "comment failure: tick exits 1" eq "$RC" 1

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 $'no lessons here'
tick
wait_run o__app__1
tick
check "failed run is never reviewed" eq "$(nclaude reviewer)" 0

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
