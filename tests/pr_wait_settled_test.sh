#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin" "$TMP/fake"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
if [ -n "${AI_AGENT:-}${CLAUDECODE:-}" ]; then
  echo "hint: wait for checks with gh pr checks --watch" >&2
fi
pr="$3"
[ "$1 $2" = "pr view" ] || { echo "unexpected: $*" >&2; exit 64; }
if [ -f "$FAKE_DIR/$pr.fail" ]; then
  echo "gh: GraphQL: Could not resolve to a PullRequest with the number of $pr." >&2
  exit 1
fi
n=$(( $(cat "$FAKE_DIR/$pr.count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_DIR/$pr.count"
f="$FAKE_DIR/$pr.$n.json"
[ -f "$f" ] || f=$(ls "$FAKE_DIR/$pr".*.json | sort -V | tail -1)
cat "$f"
FAKE
export PATH="$TMP/bin:$PATH" FAKE_DIR="$TMP/fake"
export PR_WAIT_SETTLED_INTERVAL=0 PR_WAIT_SETTLED_EMPTY_GRACE=0 PR_WAIT_SETTLED_TIMEOUT=30
unset AI_AGENT CLAUDECODE

SHA1=1111111111111111111111111111111111111111
SHA2=2222222222222222222222222222222222222222
W="$REPO/bin/pr-wait-settled"

reset() { find "$TMP/fake" -type f -delete; }
put() { echo "$3" > "$TMP/fake/$1.$2.json"; }
pr_json() { echo "{\"headRefOid\":\"$1\",\"statusCheckRollup\":[$2]}"; }
ok='{"name":"test","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/actions/runs/101/job/1"}'
skipped='{"name":"docs","status":"COMPLETED","conclusion":"SKIPPED","detailsUrl":"https://github.com/o/r/actions/runs/102/job/2"}'
bad='{"name":"lint","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/777/job/3"}'
run='{"name":"test","status":"IN_PROGRESS","conclusion":"","detailsUrl":"https://github.com/o/r/actions/runs/103/job/4"}'
ctx_ok='{"context":"legacy","state":"SUCCESS","targetUrl":"https://ci.example/build/1"}'
ctx_bad='{"context":"legacy","state":"FAILURE","targetUrl":"https://ci.example/build/1"}'

run_w() { rc=0; "$W" "$@" >"$TMP/out" 2>"$TMP/err" || rc=$?; }

echo "-- green"
reset; put 5 1 "$(pr_json $SHA1 "$ok,$skipped,$ctx_ok")"
run_w o/r 5
check "green: exit 0" "[ $rc -eq 0 ]"
check "green: one line with number, full head and state" "[ \"\$(cat '$TMP/out')\" = '5 $SHA1 green' ]"
check "green: nothing on stderr" "[ ! -s '$TMP/err' ]"

echo "-- red"
reset; put 6 1 "$(pr_json $SHA1 "$ok,$bad")"
run_w o/r 6
check "red: exit 1" "[ $rc -eq 1 ]"
check "red: names the check and its run ID" "[ \"\$(cat '$TMP/out')\" = '6 $SHA1 red: lint (run 777)' ]"

echo "-- red status context without a run"
reset; put 6 1 "$(pr_json $SHA1 "$ctx_bad")"
run_w o/r 6
check "context: red with unknown run" "grep -qx '6 $SHA1 red: legacy (run unknown)' '$TMP/out'"

echo "-- pending then green"
reset; put 7 1 "$(pr_json $SHA1 "$run")"; put 7 2 "$(pr_json $SHA1 "$ok")"
run_w o/r 7
check "settles after a poll: exit 0" "[ $rc -eq 0 ]"
check "settles after a poll: prints nothing per poll" "[ \"\$(wc -l < '$TMP/out' | tr -d ' ')\" = 1 ]"

echo "-- timeout"
reset; put 8 1 "$(pr_json $SHA1 "$run,${run/\"test\"/\"build\"}")"
PR_WAIT_SETTLED_TIMEOUT=0 run_w o/r 8
check "timeout: exit 1" "[ $rc -eq 1 ]"
check "timeout: pending count" "[ \"\$(cat '$TMP/out')\" = '8 $SHA1 pending: 2' ]"

echo "-- no checks"
reset; put 9 1 "$(pr_json $SHA1 "")"
run_w o/r 9
check "none: exit 1" "[ $rc -eq 1 ]"
check "none: none reported" "[ \"\$(cat '$TMP/out')\" = '9 $SHA1 none reported' ]"

echo "-- checks appear inside the grace"
reset; put 20 1 "$(pr_json $SHA1 "")"; put 20 2 "$(pr_json $SHA1 "$ok")"
PR_WAIT_SETTLED_EMPTY_GRACE=30 run_w o/r 20
check "grace: a late check is waited for" "[ $rc -eq 0 ] && [ \"\$(cat '$TMP/out')\" = '20 $SHA1 green' ]"

echo "-- several PRs"
reset; put 10 1 "$(pr_json $SHA1 "$ok")"; put 11 1 "$(pr_json $SHA2 "$bad")"; put 12 1 "$(pr_json $SHA1 "$run")"; put 12 2 "$(pr_json $SHA1 "$ok")"
run_w o/r 10 11 12
check "several: exit 1 when one is red" "[ $rc -eq 1 ]"
check "several: one line per PR in order" "[ \"\$(cat '$TMP/out')\" = '10 $SHA1 green
11 $SHA2 red: lint (run 777)
12 $SHA1 green' ]"

echo "-- re-run check"
old_bad='{"name":"test","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-27T10:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/900/job/1"}'
new_ok='{"name":"test","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-27T10:05:00Z","detailsUrl":"https://github.com/o/r/actions/runs/901/job/1"}'
reset; put 16 1 "$(pr_json $SHA1 "$new_ok,$old_bad")"
run_w o/r 16
check "rerun: newer success hides the older failure" "[ $rc -eq 0 ] && [ \"\$(cat '$TMP/out')\" = '16 $SHA1 green' ]"
new_bad='{"name":"test","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-27T10:05:00Z","detailsUrl":"https://github.com/o/r/actions/runs/901/job/1"}'
old_ok='{"name":"test","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-27T10:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/900/job/1"}'
reset; put 16 1 "$(pr_json $SHA1 "$old_ok,$new_bad")"
run_w o/r 16
check "rerun: a newer failure is red" "[ $rc -eq 1 ] && grep -q 'red: test (run 901)' '$TMP/out'"

echo "-- same job name in two workflows"
ci_bad='{"name":"test","workflowName":"ci","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-27T10:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/910/job/1"}'
mac_ok='{"name":"test","workflowName":"macos","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-27T10:00:05Z","detailsUrl":"https://github.com/o/r/actions/runs/911/job/1"}'
reset; put 18 1 "$(pr_json $SHA1 "$ci_bad,$mac_ok")"
run_w o/r 18
check "workflows: a red job is not hidden by a same-named green one" "[ $rc -eq 1 ] && [ \"\$(cat '$TMP/out')\" = '18 $SHA1 red: test (run 910)' ]"
ci_ok='{"name":"test","workflowName":"ci","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-27T10:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/912/job/1"}'
mac_queued='{"name":"test","workflowName":"macos","status":"QUEUED","conclusion":"","startedAt":"0001-01-01T00:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/913/job/1"}'
reset; put 19 1 "$(pr_json $SHA1 "$ci_ok,$mac_queued")"
run_w o/r 19
check "workflows: a queued job of another workflow keeps the PR pending" "[ $rc -eq 1 ] && [ \"\$(cat '$TMP/out')\" = '19 $SHA1 pending: 1' ]"
queued_rerun='{"name":"test","status":"QUEUED","conclusion":"","startedAt":"0001-01-01T00:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/914/job/1"}'
reset; put 19 1 "$(pr_json $SHA1 "$old_ok,$queued_rerun")"
run_w o/r 19
check "workflows: a queued re-run of the same job supersedes its finished attempt" "[ $rc -eq 1 ] && [ \"\$(cat '$TMP/out')\" = '19 $SHA1 pending: 1' ]"

echo "-- timeout bounds the whole run"
reset; put 17 1 "$(pr_json $SHA1 "$run")"
PR_WAIT_SETTLED_TIMEOUT=10 PR_WAIT_SETTLED_INTERVAL=30 run_w o/r 17
check "bound: no sleep that would pass the timeout" "[ $rc -eq 1 ] && [ \"\$(cat '$TMP/fake/17.count')\" = 1 ]"

echo "-- failed fetch"
reset; : > "$TMP/fake/13.fail"
run_w o/r 13
check "fetch: exit 2" "[ $rc -eq 2 ]"
check "fetch: gh's own error is shown" "grep -q 'Could not resolve to a PullRequest' '$TMP/err'"
check "fetch: no result line" "[ ! -s '$TMP/out' ]"

echo "-- usage"
run_w
check "usage: no arguments exit 2" "[ $rc -eq 2 ] && grep -q '^pr-wait-settled: usage' '$TMP/err'"
run_w o/r
check "usage: no PR exit 2" "[ $rc -eq 2 ]"
run_w o/r abc
check "usage: non-numeric PR exit 2" "[ $rc -eq 2 ]"
run_w norepo 5
check "usage: repo without owner exit 2" "[ $rc -eq 2 ]"

echo "-- gh hint"
reset; put 14 1 "$(pr_json $SHA1 "$ok")"
rc=0; AI_AGENT=1 CLAUDECODE=1 "$W" o/r 14 >"$TMP/out" 2>"$TMP/err" || rc=$?
check "hint: the fake gh prints the hint when the variables are set" "[ -n \"\$(AI_AGENT=1 gh pr view 14 2>&1 >/dev/null)\" ]"
check "hint: the watcher output holds none with both set" "[ $rc -eq 0 ] && ! grep -rq 'hint:' '$TMP/out' '$TMP/err'"
rc=0; AI_AGENT=1 "$W" o/r 14 >"$TMP/out" 2>"$TMP/err" || rc=$?
check "hint: none with AI_AGENT alone" "! grep -rq 'hint:' '$TMP/out' '$TMP/err'"
rc=0; CLAUDECODE=1 "$W" o/r 14 >"$TMP/out" 2>"$TMP/err" || rc=$?
check "hint: none with CLAUDECODE alone" "! grep -rq 'hint:' '$TMP/out' '$TMP/err'"

echo "-- gh error under the agent variables"
reset; : > "$TMP/fake/15.fail"
rc=0; AI_AGENT=1 CLAUDECODE=1 "$W" o/r 15 >"$TMP/out" 2>"$TMP/err" || rc=$?
check "error: shown without the hint" "grep -q 'Could not resolve' '$TMP/err' && ! grep -q 'hint:' '$TMP/err'"

[ "$fail" -eq 0 ]
