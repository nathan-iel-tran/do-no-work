#!/bin/bash
set -euo pipefail
# shellcheck source=tests/e2e_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/e2e_fixture.sh"

KEY=o__app__1
LESSON='- run tests with bash tests/run.sh'
DAY=2026-12-16
librarian() { TEAM_TODAY=$DAY TEAM_NOW=${DAY}T15:30:00Z "$T/bin/team-librarian" 2>"$T/lib.err"; }
status_json() { RC=0; OUT="$("$T/bin/team-status" --json 2>"$T/status.err")" || RC=$?; }
remote_main() { git --git-dir="$FAKE/remotes/$1.git" rev-parse main; }
pr_comments() { comments | grep -c "^PR .*: $1" || true; }

echo "-- owner request to lesson"
e2e_world
e2e_queue eng "ship README.md 'hello world' 'add hello' '$LESSON'"
check "chief: the write guard lets the issue body be written" file_issue 1 'Add hello'
check "chief: the issue exists as o/app#1" eq "$(jq -r .title "$FAKE/gh/issues/$KEY.json")" 'Add hello'
check "chief: the guard itself denies a merge and says why" e2e_denied 'gh pr merge is not allowed' 'gh pr merge 1 -R o/app --squash'
check "chief: the denied merge never reaches gh" eq "$(ncalls 'pr merge')" 0
check "chief: ready passes the guard" ready 1
check "chief: the ready event names the trusted actor" eq "$(jq -r '.[0].actor.login' "$FAKE/gh/events/$KEY.json")" alice
tick
check "claim: ready swapped for claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
check "claim: the claim posts no comment" eq "$(comments | grep -c '^ISSUE' || true)" 0
check "claim: the record is running" eq "$(rec $KEY .status)" running
wait_run $KEY
tick
check "finalise: the record is pr" eq "$(rec $KEY .status)" pr
check "finalise: the PR url is the one the engineer opened" eq "$(rec $KEY .pr)" https://github.com/o/app/pull/2
check "finalise: one run" eq "$(rec $KEY .runs)" 1
check "finalise: the proof gate passed" eq "$(rec $KEY .checks.status)" passed
check "finalise: the issue keeps claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
check "finalise: the PR head is the pushed commit" eq "$(jq -r .headRefOid "$FAKE/gh/prs/o__app__2.json")" "$(git --git-dir="$FAKE/remotes/o__app.git" rev-parse issue-1-run1)"
check "finalise: the PR body closes the issue" has "$(jq -r .body "$FAKE/gh/prs/o__app__2.json")" 'Closes #1'
pr_body() { jq -r .body "$FAKE/gh/prs/o__$1.json"; }
template_ok() { pr_body "$1" | "$REPO/tests/fixtures/pr-template/check-pr-body.sh" >/dev/null; }
check "finalise: the scripted PR body passes the fleet PR template checker" template_ok app__2
RC=0
OUT="$(printf '## What\nx\n\n## Why\nCloses #1\n\n## Proof\nout\n\n## Risk + rollback\n**Risk:** none\n' | "$REPO/tests/fixtures/pr-template/check-pr-body.sh" 2>&1)" || RC=$?
check "template: a body with Closes first under Why fails the checker" eq "$RC" 1
check "template: and the Why ID is its only problem" eq "$(has "$OUT" "'## Why' must start with an ID" && has "$OUT" '(1 problem(s))' && echo yes)" yes
check "finalise: one reviewer comment on the PR" eq "$(pr_comments '## team reviewer')" 1
check "finalise: only the chief ever adds ready" eq "$(ncalls '--add-label ready')" 1
tick --gc
check "gc: an open issue keeps its worktree" test -d "$(e2e_work_dir $KEY)"
check "gc: an open issue keeps its record" test -f "$TEAM_STATE_DIR/runs/$KEY.json"
check "merge: the PR merges" e2e_merge_pr o/app 2
check "merge: the issue is closed" eq "$(jq -r .state "$FAKE/gh/issues/$KEY.json")" CLOSED
check "merge: main holds the pushed commit" eq "$(remote_main o__app)" "$(jq -r .headRefOid "$FAKE/gh/prs/o__app__2.json")"
jq -c '.number = 90 | .url = "https://github.com/o/app/pull/90" | .author.login = "mallory"' "$FAKE/gh/prs/o__app__2.json" >"$FAKE/gh/prs/o__app__90.json"
before="$(remote_main o__team-config)"
e2e_queue librarian "lesson hello.md Hello 'Run the tests with bash tests/run.sh.'" "counts 1 0 0"
RC=0
librarian || RC=$?
check "librarian: exits 0" eq "$RC" 0
check "librarian: one new commit on the config remote" eq "$(git --git-dir="$FAKE/remotes/o__team-config.git" rev-list --count "$before..main")" 1
check "librarian: the commit message counts the lesson" eq "$(git --git-dir="$FAKE/remotes/o__team-config.git" log -1 --format=%s main)" 'librarian: +1 lessons, 0 merged, 0 flagged stale'
check "librarian: the lesson file is on the remote main" has "$(git --git-dir="$FAKE/remotes/o__team-config.git" show main:lessons/hello.md)" 'Run the tests'
check "librarian: the night record is done with one PR" eq "$(jq -r '"\(.status) \(.prs)"' "$TEAM_STATE_DIR/librarian/$DAY.json")" 'done 1'
check "librarian: a merged PR by an author outside label_actors is skipped and said so" has "$(cat "$TEAM_STATE_DIR/librarian/$DAY.log")" 'skipped https://github.com/o/app/pull/90: author mallory'
RC=0
OUT="$("$T/bin/team-status" 2>"$T/status.err")" || RC=$?
check "status: exits 0" eq "$RC" 0
check "status: the pr line for o/app#1 shows runs=1 and checks=passed" has "$(grep '^pr ' <<<"$OUT")" '  o/app#1  runs=1 checks=passed  '
check "status: the librarian line for the night shows status=done" eq "$(grep -cE "^librarian  $DAY  .*status=done( |$)" <<<"$OUT")" 1
check "before gc: the approved text, settings and run directory exist" test -f "$TEAM_STATE_DIR/runs/$KEY.approved" -a -f "$TEAM_STATE_DIR/runs/$KEY.settings" -a -d "$(e2e_run_io $KEY)"
tick --gc
check "gc: a merged run drops its worktree" test ! -d "$(e2e_work_dir $KEY)"
check "gc: a merged run drops its record" test ! -f "$TEAM_STATE_DIR/runs/$KEY.json"
check "gc: the worktree went through safe-worktree-remove" has "$(cat "$FAKE/swr.calls")" "$KEY"
check "gc: the approved text, settings and run directory are dropped" none_exist "$TEAM_STATE_DIR/runs/$KEY.approved" "$TEAM_STATE_DIR/runs/$KEY.settings" "$(e2e_run_io $KEY)"
check "gc: the log is kept" test -f "$TEAM_STATE_DIR/runs/$KEY.log"
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- claims on: the claim is posted at the start and gone when the run ends"
e2e_world
mkdir -p "$E2E/claimbin"
cp "$REPO/tests/team_claims_fake_gh.sh" "$E2E/claimbin/gh"
chmod +x "$E2E/claimbin/gh"
export FAKE_BASE_GH="$E2E/bin/gh" PATH="$E2E/claimbin:$PATH"
e2e_cfg '. + {cross_host_claims: true}'
e2e_queue eng "ship README.md 'hello world' 'add hello' '$LESSON'"
file_issue 1 'Add hello'
ready 1
claims_left() { jq -r '[.[] | select(.body | startswith("<!-- dnw-claim:v1"))] | length' "$FAKE/gh/comments/$KEY.json"; }
tick
check "claims: one claim comment while the run is live" eq "$(claims_left)" 1
check "claims: the issue is claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
wait_run $KEY
tick
check "claims: the run still ends as pr" eq "$(rec $KEY .status)" pr
check "claims: the claim is released with the run" eq "$(claims_left)" 0
check "claims: no claim file left" test ! -e "$TEAM_STATE_DIR/claims/$KEY"
check "claims: no unhandled gh call and no network" e2e_offline

echo "-- team-status --json at the running, question and pr stages"
e2e_world
e2e_cfg '.chief_answers = true'
e2e_queue eng "hang run" "ship README.md 'hello world' 'add hello' '$LESSON'"
e2e_queue eng "question 'Which greeting format?'"
e2e_queue chief-answer "escalate 'the owner decides the format'"
file_issue 1 'Add hello'
ready 1
tick
e2e_wait_entered run
status_json
check "running: status exits 0" eq "$RC" 0
check "running: one record, running, alive" eq "$(jq -r '.[0] | "\(.repo) \(.issue) \(.status) \(.runs) \(.alive)"' <<<"$OUT")" 'o/app 1 running 1 true'
check "running: ended is null and pr is empty" eq "$(jq -c '.[0] | [.ended, .pr]' <<<"$OUT")" '[null,""]'
e2e_release run
wait_run $KEY
tick
file_issue 2 'Add goodbye'
ready 3
tick
wait_run o__app__3
tick
status_json
check "stages: status exits 0" eq "$RC" 0
check "stages: the pr and question records are both listed" eq "$(jq -r 'map("\(.issue) \(.status)") | sort | join(",")' <<<"$OUT")" '1 pr,3 question'
check "question: the question text and count" eq "$(jq -r '.[] | select(.issue == 3) | "\(.questions) \(.question)"' <<<"$OUT")" '1 Which greeting format?'
check "question: the chief log holds the escalation" eq "$(jq -r '.[] | select(.issue == 3) | .chief_log | map(.outcome) | join(",")' <<<"$OUT")" escalated
check "pr: the url, a dead pid and the gate result" eq "$(jq -r '.[] | select(.issue == 1) | "\(.pr) \(.alive) \(.checks.status)"' <<<"$OUT")" 'https://github.com/o/app/pull/2 false passed'
check "every record has the fields team-watch reads" jqt 'all(.[];
  (.repo | type == "string") and (.issue | type == "number") and (.status | type == "string") and (.runs | type == "number")
  and (.questions == null or (.questions | type == "number"))
  and ([.started, .ended, .pr, .reason, .question] | all(. == null or type == "string"))
  and (.alive | type == "boolean")
  and ((.chief_log // []) | type == "array" and all(type == "object" and (.at | type == "string") and (.outcome | type == "string"))))' <<<"$OUT"
printf 'not json\n' >"$TEAM_STATE_DIR/runs/o__bad__9.json"
status_json
check "unreadable record: exit 1" eq "$RC" 1
check "unreadable record: the other records are still printed" eq "$(jq length <<<"$OUT")" 2
check "unreadable record: stderr names the file" has "$(cat "$T/status.err")" 'unreadable record'
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- the librarian refuses a config dir that is not its repo root"
e2e_world
other="$T/other"
git init -q -b main "$other"
mkdir -p "$other/sub"
cp "$TEAM_CONFIG_DIR/config.json" "$other/sub/"
git -C "$other" add -A
git -C "$other" commit -q -m seed
git init -q --bare -b main "$T/other.git"
git -C "$other" remote add origin "$T/other.git"
git -C "$other" push -q -u origin main
git -C "$other" remote set-head origin main
ln -s "$other/sub" "$T/cfglink"
export TEAM_CONFIG_DIR="$T/cfglink"
heads="$(remote_main o__team-config) $(git --git-dir="$T/other.git" rev-parse main)"
jq -nc '{repository: {name: "app", nameWithOwner: "o/app"}, number: 5, title: "t", url: "https://github.com/o/app/pull/5", body: "## Lessons\n- a fact", author: {login: "fake-eng-app[bot]"}, state: "MERGED", mergedAt: "2026-12-15T12:00:00Z"}' >"$FAKE/gh/prs/o__app__5.json"
e2e_queue librarian "lesson hello.md Hello 'A fact.'" "counts 1 0 0"
RC=0
librarian || RC=$?
check "symlinked subdirectory: exits 1" eq "$RC" 1
check "symlinked subdirectory: the librarian model never ran on the merged PR that was waiting" eq "$(nclaude librarian) $(ls "$E2E/script/librarian")" '0 001'
check "symlinked subdirectory: the night record failed and says why" eq "$(jq -r '"\(.status) \(.summary | contains("is not the root of its git repo"))"' "$TEAM_STATE_DIR/librarian/$DAY.json")" 'failed true'
check "symlinked subdirectory: one DM" eq "$(e2e_notifications | grep -c 'librarian:')" 1
check "symlinked subdirectory: no PR search ran" eq "$(ncalls 'search prs')" 0
check "symlinked subdirectory: neither remote gained a commit" eq "$(remote_main o__team-config) $(git --git-dir="$T/other.git" rev-parse main)" "$heads"
check "offline: no unhandled gh call and no network" e2e_offline

echo "-- a narration comment fails the proof gate, then a fresh run passes"
NARRATED=$'#!/bin/bash\n# loop over the files\nfor f in a b; do echo "$f"; done'
CLEAN=$'#!/bin/bash\nfor f in a b; do echo "$f"; done'
e2e_world
e2e_queue eng "ship scripts/x.sh $(printf %q "$NARRATED") 'add x' '- one'"
e2e_queue eng "ship scripts/x.sh $(printf %q "$CLEAN") 'add x' '- one'"
file_issue 1 'Add x'
ready 1
tick
wait_run $KEY
tick
check "gate failure: the run is blocked on the comment check" eq "$(rec $KEY '"\(.status) \(.reason)"')" 'blocked proof gate failed: comments'
check "gate failure: needs-human replaces claimed:eng" eq "$(labels_of o/app 1)" needs-human
check "gate failure: one checks comment quotes the error line" eq "$(pr_comments '## team checks')" 1
check "gate failure: the comment names the offending line" has "$(comments)" '::error file=scripts/x.sh,line=2::'
check "gate failure: no reviewer ran" eq "$(pr_comments '## team reviewer')" 0
first_wt="$(e2e_work_dir $KEY)"
e2e_chief 'gh issue edit -R o/app 1 --add-label ready --remove-label needs-human'
tick
check "rerun: the worktree holding the first run's commit is kept, not removed" test ! -e "$FAKE/swr.calls" -a -d "$first_wt"
wait_run $KEY
tick
check "rerun: the record is pr after two runs" eq "$(rec $KEY '"\(.status) \(.runs) \(.checks.status)"')" 'pr 2 passed'
check "rerun: the new PR is the second one opened" eq "$(rec $KEY .pr)" https://github.com/o/app/pull/3
check "rerun: claimed:eng is back" eq "$(labels_of o/app 1)" claimed:eng
check "offline: no unhandled gh call and no network" e2e_offline
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
