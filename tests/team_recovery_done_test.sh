#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- done result"

put_pr() {
  jq -nc --arg s "$3" --arg c "$4" --arg u "https://github.com/$1/pull/$2" --arg l "${5:-}" \
    '{state: $s, createdAt: $c, url: $u, closingIssuesReferences: ($l | if . == "" then [] else split(" ") | map({url: .}) end)}' >"$FAKE/gh/prs/$(rkey "$1" "$2").json"
}
LINK="https://github.com/o/app/issues/1"
done_run() {
  export FAKE_CLAUDE_MODE=rawjson FAKE_RESULT_JSON="$1"
  trusted_issue o/app 1 ready
  tick
  wait_run o__app__1
  tick
}
issue_state() { jq -r .state "$FAKE/gh/issues/o__app__1.json"; }
refused() {
  check "$1: failed" eq "$(rec o__app__1 .status)" failed
  check "$1: reason" has "$(rec o__app__1 .reason)" "$2"
  check "$1: issue stays open" eq "$(issue_state)" OPEN
  check "$1: needs-human" has "$(labels_of o/app 1)" needs-human
}

URL="https://github.com/o/app/pull/34"

new_env
put_pr o/app 34 MERGED 2026-02-01T00:00:00Z "$LINK"
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
check "merged and newer: done" eq "$(rec o__app__1 .status)" "done"
check "merged and newer: pr recorded" eq "$(rec o__app__1 .pr)" "$URL"
check "merged and newer: issue closed" eq "$(issue_state)" CLOSED
check "merged and newer: claimed:eng dropped" lacks "$(labels_of o/app 1)" claimed:eng
check "merged and newer: no needs-human" lacks "$(labels_of o/app 1)" needs-human
check "merged and newer: one comment with the link" eq "$(comments | grep -c "ISSUE o/app#1: .*$URL" || true)" 1
check "merged and newer: the model was run once and nothing else cost tokens" nclaude_is eng 1

new_env
put_pr o/app 34 OPEN 2026-02-01T00:00:00Z "$LINK"
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
refused "open PR" "not merged"

new_env
put_pr o/app 34 MERGED 2025-12-01T00:00:00Z "$LINK"
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
refused "PR older than the issue" "before the issue"

new_env
put_pr o/app 34 MERGED 2026-02-01T00:00:00Z
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
refused "unrelated merged later PR" "does not close this issue"
check "unrelated merged later PR: no comment" eq "$(comments | grep -c "nothing left to do" || true)" 0

new_env
put_pr o/app 34 MERGED 2026-02-01T00:00:00Z "https://github.com/o/app/issues/2 https://github.com/o/other/issues/1"
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
refused "PR closing other issues" "does not close this issue"

new_env
put_pr o/other 9 MERGED 2026-02-01T00:00:00Z
done_run '{"status":"done","pr":"https://github.com/o/other/pull/9"}'
refused "PR in another repo" "pr url"
check "PR in another repo: PR never read" eq "$(ncalls 'pr view')" 0

new_env
done_run '{"status":"done"}'
refused "no pr field" "pr url"

new_env
done_run "{\"status\":\"done\",\"pr\":\"$URL\"}"
refused "unreadable PR" "cannot read"

wrap_gh_failures

new_env
put_pr o/app 34 MERGED 2026-02-01T00:00:00Z "$LINK"
export FAKE_CLAUDE_MODE=rawjson FAKE_RESULT_JSON="{\"status\":\"done\",\"pr\":\"$URL\"}"
trusted_issue o/app 1 ready
tick
wait_run o__app__1
set_issue_state o/app 1 CLOSED
GH_FAIL_ON="issue close" tick
check "already closed issue: done" eq "$(rec o__app__1 .status)" "done"
check "already closed issue: close never called" eq "$(ncalls 'issue close')" 0

new_env
put_pr o/app 34 MERGED 2026-02-01T00:00:00Z "$LINK"
export FAKE_CLAUDE_MODE=rawjson FAKE_RESULT_JSON="{\"status\":\"done\",\"pr\":\"$URL\"}"
trusted_issue o/app 1 ready
tick
wait_run o__app__1
GH_FAIL_ON="issue close" tick
refused "close fails" "cannot close the issue"

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
