#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- finalise"
URL="https://github.com/o/app/pull/34"

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "pr with Lessons: record is pr" eq "$(rec o__app__1 .status)" pr
check "pr with Lessons: url recorded" eq "$(rec o__app__1 .pr)" "$URL"
check "pr with Lessons: ended set" test "$(rec o__app__1 .ended)" != null
check "pr with Lessons: issue keeps claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
check "pr with Lessons: no needs-human comment" eq "$(comments | grep -c '^ISSUE' || true)" 0
check "pr with Lessons: pid file removed" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.pid"
check "pr with Lessons: ready never re-added" never_ready

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 $'## Summary\r\nDid it\r\n\r\n## Lessons\r\n- crlf\r\n'
tick
wait_run o__app__1
tick
check "pr with Lessons and CRLF line endings: pr" eq "$(rec o__app__1 .status)" pr

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 $'## Summary\nDid it\n'
tick
wait_run o__app__1
tick
check "pr without Lessons: failed" eq "$(rec o__app__1 .status)" failed
check "pr without Lessons: reason" eq "$(rec o__app__1 .reason)" "missing lessons"
check "pr without Lessons: needs-human added" has "$(labels_of o/app 1)" needs-human
check "pr without Lessons: claimed:eng removed" lacks "$(labels_of o/app 1)" claimed:eng
check "pr without Lessons: comment names the reason" has "$(comments)" 'missing lessons'
check "pr without Lessons: comment on issue 1" has "$(comments)" 'ISSUE o/app#1'
check "pr without Lessons: ready never re-added" never_ready
check "pr without Lessons: needs-human label created" eq "$(ncalls 'label create needs-human')" 1
check "pr without Lessons: needs-human uses the shared table colour" has "$(calls | grep 'label create needs-human')" '--color d93f0b --description A team run failed or is blocked and needs a person'

for body in $'### Lessons\n- x' $'see ## Lessons below' $'## lessons\n- x' $'## Lessons learned\n- x'; do
  new_env
  trusted_issue o/app 1 ready
  add_pr o/app 34 "$body"
  tick
  wait_run o__app__1
  tick
  check "Lessons check is exact (not '${body%%$'\n'*}')" eq "$(rec o__app__1 .reason)" "missing lessons"
done

new_env
trusted_issue o/app 1 ready
export FAKE_PR_URL="https://github.com/o/other/pull/9"
add_pr o/other 9 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "pr url in another repo: failed" eq "$(rec o__app__1 .status)" failed
check "pr url in another repo: reason" has "$(rec o__app__1 .reason)" 'pr url'
check "pr url in another repo: PR never read" eq "$(ncalls 'pr view')" 0

new_env
trusted_issue o/app 1 ready
export FAKE_PR_URL="https://example.com/o/app/pull/34"
tick
wait_run o__app__1
tick
check "pr url on another host: failed" eq "$(rec o__app__1 .status)" failed

new_env
trusted_issue o/app 1 ready
export FAKE_PR_URL="https://github.com/o/app/pull/34x"
tick
wait_run o__app__1
tick
check "pr url with a non-numeric tail: failed" eq "$(rec o__app__1 .status)" failed

new_env
trusted_issue o/app 1 ready
export FAKE_PR_URL="https://github.com/O/App/pull/34"
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "pr url repo match is case-insensitive" eq "$(rec o__app__1 .status)" pr

new_env
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
: >"$FAKE/gh/prview_fail"
tick
wait_run o__app__1
tick
check "pr view failure: failed" eq "$(rec o__app__1 .status)" failed
check "pr view failure: not reported as missing lessons" lacks "$(rec o__app__1 .reason)" 'missing lessons'

new_env
export FAKE_CLAUDE_MODE=handoff
trusted_issue o/app 1 ready
tick
wait_run o__app__1
cfg '. + {concurrency: 2}'
export FAKE_CLAUDE_MODE=sleep
tick
check "handoff with HANDOFF.md: resumed after reap, runs counted" eq "$(rec o__app__1 .runs)" 2
check "handoff with HANDOFF.md: HANDOFF.md present in worktree" test -f "$TEAM_STATE_DIR/runs/o__app__1.io/HANDOFF.md"
check "handoff: never needs-human" lacks "$(labels_of o/app 1)" needs-human
check "handoff: issue keeps claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
check "handoff: stale result file cleared before the resume" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.io/result.json"

new_env
export FAKE_CLAUDE_MODE=handoff FAKE_NO_HANDOFF_MD=1
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "handoff without HANDOFF.md: failed" eq "$(rec o__app__1 .status)" failed
check "handoff without HANDOFF.md: reason" has "$(rec o__app__1 .reason)" 'HANDOFF.md'
check "handoff without HANDOFF.md: needs-human" has "$(labels_of o/app 1)" needs-human

new_env
export FAKE_CLAUDE_MODE=blocked FAKE_REASON='denied: Bash(docker:*)'
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "blocked: record blocked" eq "$(rec o__app__1 .status)" blocked
check "blocked: reason kept" eq "$(rec o__app__1 .reason)" 'denied: Bash(docker:*)'
check "blocked: needs-human added" has "$(labels_of o/app 1)" needs-human
check "blocked: claimed:eng removed" lacks "$(labels_of o/app 1)" claimed:eng
check "blocked: comment carries the reason" has "$(comments)" 'denied: Bash(docker:*)'
check "blocked: comment names the status" has "$(comments)" 'blocked'
check "blocked: comment carries the log basename only" has "$(comments)" 'o__app__1.log'
check "blocked: comment has no state path" lacks "$(comments)" "$TEAM_STATE_DIR"
check "blocked: ready never re-added" never_ready
check "blocked: needs-human in a single edit with claimed:eng removal" has "$(calls | grep 'issue edit' | tail -1)" '--remove-label claimed:eng'

new_env
export FAKE_CLAUDE_MODE=blocked
FAKE_REASON="$(printf 'line one\nline two\033[31m %s' "$(printf 'x%.0s' $(seq 1 600))")"
export FAKE_REASON
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "blocked reason: comment is a single line" eq "$(comments | grep -c '^ISSUE')" 1
check "blocked reason: control characters stripped" lacks "$(comments)" $'\033'
check "blocked reason: clipped" test "$(comments | wc -c | tr -d ' ')" -lt 700

new_env
export FAKE_CLAUDE_MODE=nores FAKE_CLAUDE_EXIT=3
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "crash with no result: failed" eq "$(rec o__app__1 .status)" failed
check "crash with no result: exit code in the reason" has "$(rec o__app__1 .reason)" '3'
check "crash with no result: needs-human" has "$(labels_of o/app 1)" needs-human
check "crash with no result: ready never re-added" never_ready

new_env
export FAKE_CLAUDE_MODE=pr FAKE_CLAUDE_EXIT=1
trusted_issue o/app 1 ready
add_pr o/app 34 "$GOOD_BODY"
tick
wait_run o__app__1
tick
check "non-zero exit with a result file: failed" eq "$(rec o__app__1 .status)" failed
check "non-zero exit with a result file: exit code in the reason" has "$(rec o__app__1 .reason)" '1'

new_env
export FAKE_CLAUDE_MODE=nores
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "exit 0 and no result file: failed" eq "$(rec o__app__1 .status)" failed
check "exit 0 and no result file: reason" has "$(rec o__app__1 .reason)" 'result'

new_env
export FAKE_CLAUDE_MODE=nores_denied
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "denials: failed" eq "$(rec o__app__1 .status)" failed
check "denials: reason keeps no result file" has "$(rec o__app__1 .reason)" 'no result file'
check "denials: reason names the denied Write and its path" has "$(rec o__app__1 .reason)" 'Write /w/.claude/team/result.json'
check "denials: reason names the denied Bash command" has "$(rec o__app__1 .reason)" 'Bash gh pr create'
check "denials: reason has only the command head" lacks "$(rec o__app__1 .reason)" '--body-file'
check "denials: reason redacts a token" lacks "$(rec o__app__1 .reason)" 'ghp_'
check "denials: reason defangs a mention" lacks "$(rec o__app__1 .reason)" '@org'
check "denials: reason defangs a link" lacks "$(rec o__app__1 .reason)" '://'
check "denials: the comment carries no token or mention" lacks "$(comments)" 'ghp_ABCDEF'
check "denials: reason carries no file content" lacks "$(rec o__app__1 .reason)" 'SECRET-FILE-CONTENT'
check "denials: the comment names the denied tool" has "$(comments)" 'denied: Write'

new_env
export FAKE_CLAUDE_MODE=badjson
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "invalid result JSON: failed" eq "$(rec o__app__1 .status)" failed
check "invalid result JSON: reason" has "$(rec o__app__1 .reason)" 'result'

new_env
export FAKE_CLAUDE_MODE=badstatus
trusted_issue o/app 1 ready
tick
wait_run o__app__1
tick
check "unknown result status: failed" eq "$(rec o__app__1 .status)" failed

new_env
export FAKE_CLAUDE_MODE=sleep
trusted_issue o/app 1 ready
tick
wait_for test -s "$FAKE/claude/sleep.pid"
tick
check "a live run younger than max_run_minutes is left alone" eq "$(rec o__app__1 .status)" running
sleeper="$(cat "$FAKE/claude/sleep.pid")"
touch -t 200001010000 "$TEAM_STATE_DIR/runs/o__app__1.pid"
tick
check "timeout: record failed" eq "$(rec o__app__1 .status)" failed
check "timeout: reason" eq "$(rec o__app__1 .reason)" timeout
check "timeout: the engineer's child process is killed" wait_for gone "$sleeper"
check "timeout: the engineer process is killed" wait_for gone "$(cat "$(claude_file eng pid)")"
check "timeout: pid file removed" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.pid"
check "timeout: needs-human added" has "$(labels_of o/app 1)" needs-human
check "timeout: comment says timeout" has "$(comments)" 'timeout'
check "timeout: ready never re-added" never_ready

new_env
export FAKE_CLAUDE_MODE=sleep
trusted_issue o/app 1 ready
tick
wait_for test -s "$FAKE/claude/sleep.pid"
rm -f "$TEAM_STATE_DIR/runs/o__app__1.pid"
tick
check "running record with no pid file is failed as lost" eq "$(rec o__app__1 .status)" failed
check "running record with no pid file: reason" has "$(rec o__app__1 .reason)" 'lost'
check "running record with no pid file: needs-human" has "$(labels_of o/app 1)" needs-human
kill "$(cat "$FAKE/claude/sleep.pid")"
wait_for test -f "$TEAM_STATE_DIR/runs/o__app__1.exit"

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
