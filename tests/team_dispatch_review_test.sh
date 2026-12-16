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
check "reviewer argv: -p --agent reviewer" grep -qx -- 'reviewer' "$rargs"
check "reviewer argv: dontAsk with read-only tools" grep -qxF -- 'Read Grep Glob' "$rargs"
check "reviewer prompt: diff text not in the prompt" lacks "$rprompt" 'reviewme'
check "reviewer prompt: says the diff is untrusted data" has "$rprompt" 'untrusted data'
check "reviewer input file: holds the fenced diff" grep -qF 'reviewme' "$TEAM_STATE_DIR/worktrees/o__app__1/.claude/team/review-input.md"
rfence="$(sed -n 's/.*<<<\(TEAMDATA-[0-9a-f]*\).*/\1/p' <<<"$rprompt" | head -1)"
check "reviewer input file: fenced with the prompt's fence" eq "$(head -1 "$TEAM_STATE_DIR/worktrees/o__app__1/.claude/team/review-input.md")" "<<<$rfence"
check "reviewer runs in the worktree" eq "$(cat "$(claude_file reviewer cwd)")" "$(cd "$TEAM_STATE_DIR/worktrees/o__app__1" && pwd -P)"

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

echo "-- gc"
new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'uses: claude-review.yml\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
wt="$TEAM_STATE_DIR/worktrees/o__app__1"
tick --gc
check "gc keeps the worktree of an open issue and open PR" test -d "$wt"
check "gc keeps the record" test -f "$TEAM_STATE_DIR/runs/o__app__1.json"
check "gc calls safe-worktree-remove for nothing yet" test ! -e "$FAKE/swr.calls"
set_issue_state o/app 1 CLOSED
tick --gc
check "gc removes the worktree of a closed issue" has "$(cat "$FAKE/swr.calls")" "$wt"
check "gc drops the record" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"
check "gc drops the approved text" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.approved"
check "gc exits 0" eq "$RC" 0

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'uses: claude-review.yml\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
set_pr_state o/app 34 MERGED
tick --gc
check "gc removes the worktree of a merged PR" has "$(cat "$FAKE/swr.calls")" "o__app__1"
check "gc after a merged PR drops the record" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'uses: claude-review.yml\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
set_pr_state o/app 34 CLOSED
tick --gc
check "gc removes the worktree of a closed PR" has "$(cat "$FAKE/swr.calls")" "o__app__1"

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
printf 'uses: claude-review.yml\n' >"$FAKE/gh/contents/o__app.review.yml"
tick
wait_run o__app__1
tick
set_issue_state o/app 1 CLOSED
: >"$FAKE/swr_refuse"
tick --gc
check "gc keeps the record when safe-worktree-remove refuses" test -f "$TEAM_STATE_DIR/runs/o__app__1.json"
check "gc reports the refusal with exit 1" eq "$RC" 1

new_env
export FAKE_CLAUDE_MODE=sleep
trusted_issue o/app 1 ready
tick
wait_for test -s "$FAKE/claude/sleep.pid"
set_issue_state o/app 1 CLOSED
tick --gc
check "gc leaves a live run's worktree alone" test ! -e "$FAKE/swr.calls"

new_env
mkdir -p "$TEAM_STATE_DIR/worktrees/o__app__7"
tick --gc
check "gc skips a worktree with no record" test ! -e "$FAKE/swr.calls"
check "gc with no record still exits 0" eq "$RC" 0

new_env
mkdir -p "$TEAM_STATE_DIR/lock"
echo "$$" >"$TEAM_STATE_DIR/lock/pid"
tick --gc
check "gc under a held lock exits 3" eq "$RC" 3

echo "-- question: asking"
new_env
export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the old column order?'
trusted_issue o/app 1 ready "Export" "Add an export"
asked
check "question: record status" eq "$(rec o__app__1 .status)" question
check "question: record counts the round" eq "$(rec o__app__1 .questions)" 1
check "question: record keeps the text" eq "$(rec o__app__1 .question)" 'Keep the old column order?'
check "question: record keeps the comment id" eq "$(rec o__app__1 '.question_comment > 1000')" true
check "question: no reason recorded" eq "$(rec o__app__1 .reason)" ""
check "question: ended set" test "$(rec o__app__1 .ended)" != null
check "question: claimed:eng swapped for question" eq "$(labels_of o/app 1)" question
check "question: swapped in one edit" has "$(calls | grep 'issue edit' | tail -1)" '--add-label question --remove-label claimed:eng'
check "question: label created once" eq "$(ncalls 'label create question')" 1
lbl_line="$(grep -nF 'label create question' "$FAKE/gh/calls.log" | head -1 | cut -d: -f1)"
edit_line="$(grep -nF -- '--add-label question' "$FAKE/gh/calls.log" | head -1 | cut -d: -f1)"
check "question: label created before the edit" test "$lbl_line" -lt "$edit_line"
check "question: one team question comment" eq "$(comment_count o/app 1 '## team question')" 1
check "question: comment is the header and the text" eq "$(last_comment o/app 1)" $'## team question\n\nKeep the old column order?'
check "question: comment posted from a file" has "$(calls | grep 'issue comment')" '--body-file'
check "question: worktree kept" test -d "$(wt1)"
check "question: HANDOFF.md kept" test -f "$(wt1)/.claude/HANDOFF.md"
check "question: no needs-human" lacks "$(labels_of o/app 1)" needs-human
check "question: pid file removed" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.pid"
check "question: ready never re-added" never_ready
check "question: no reviewer run" eq "$(nclaude reviewer)" 0
tick
check "question: a parked issue is left alone by the next tick" wait_for nclaude_is eng 1
check "question: still question after another tick" eq "$(rec o__app__1 .status)" question

echo "-- question: unusable results"
bad_question() {
  check "$1: failed" eq "$(rec o__app__1 .status)" failed
  check "$1: reason" has "$(rec o__app__1 .reason)" "$2"
  check "$1: needs-human added" has "$(labels_of o/app 1)" needs-human
  check "$1: claimed:eng removed" lacks "$(labels_of o/app 1)" claimed:eng
  check "$1: no question label" lacks "$(labels_of o/app 1)" question
  check "$1: no team question comment" lacks "$(comments)" 'team question'
  check "$1: ready never re-added" never_ready
}
new_env
export FAKE_CLAUDE_MODE=question FAKE_NO_HANDOFF_MD=1
trusted_issue o/app 1 ready
asked
bad_question "question without HANDOFF.md" "question without HANDOFF.md"
for spec in 'missing|{"status":"question"}' 'a number|{"status":"question","question":42}' 'an object|{"status":"question","question":{"a":1}}' \
  'blank|{"status":"question","question":" \n\t "}' 'control characters only|{"status":"question","question":"\u0001\u0002\u001b"}'; do
  new_env
  export FAKE_CLAUDE_MODE=rawjson FAKE_RESULT_JSON="${spec#*|}"
  trusted_issue o/app 1 ready
  asked
  bad_question "question ${spec%%|*}" "invalid question"
done
new_env
long="$(printf 'x%.0s' $(seq 1 4001))"
export FAKE_CLAUDE_MODE=question FAKE_QUESTION="$long"
trusted_issue o/app 1 ready
asked
bad_question "oversized question" "question too long"
new_env
long="$(printf 'x%.0s' $(seq 1 4000))"
export FAKE_CLAUDE_MODE=question FAKE_QUESTION="$long"
trusted_issue o/app 1 ready
asked
check "a question of exactly 4000 bytes is accepted" eq "$(rec o__app__1 .status)" question


echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
