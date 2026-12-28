#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin" "$TMP/seq"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE_SEQ/calls.log"
[ ! -f "$FAKE_SEQ/fail" ] || { echo "gh: HTTP 502" >&2; exit 1; }
n=$(( $(cat "$FAKE_SEQ/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_SEQ/count"
f="$FAKE_SEQ/$n.json"
[ -f "$f" ] || f=$(ls "$FAKE_SEQ"/*.json | sort -V | tail -1)
cat "$f"
FAKE
export PATH="$TMP/bin:$PATH" FAKE_SEQ="$TMP/seq" PR_WAIT_INTERVAL=0 PR_WAIT_DEQUEUE_GRACE=0 PR_WAIT_TIMEOUT=30

seq_reset() { find "$TMP/seq" -type f -delete; }
put() { echo "{\"data\":{\"repository\":{\"pullRequest\":{\"state\":\"$2\",\"isInMergeQueue\":$3}}}}" > "$TMP/seq/$1.json"; }
PW="$REPO/bin/pr-wait-merged"
run() { rc=0; "$PW" "$@" > "$TMP/out" 2> "$TMP/err" || rc=$?; }

echo "-- merged"
seq_reset; put 1 OPEN true; put 2 OPEN true; put 3 MERGED false
run o/r 5
check "exit 0 once the state is MERGED" "[ $rc -eq 0 ]"
check "it polled until then" "[ \"\$(cat '$TMP/seq/count')\" = 3 ]"
check "it prints merged" "grep -qi 'merged' '$TMP/out'"
check "it asks GraphQL for the state and isInMergeQueue of the right PR" "grep -q 'graphql' '$TMP/seq/calls.log' && grep -q 'isInMergeQueue' '$TMP/seq/calls.log' && grep -q 'o=o' '$TMP/seq/calls.log' && grep -q 'n=r' '$TMP/seq/calls.log' && grep -q 'p=5' '$TMP/seq/calls.log'"

echo "-- dequeued but still open"
seq_reset; put 1 OPEN true; put 2 OPEN false
run o/r 5
check "exit 1" "[ $rc -eq 1 ]"
check "it says the PR left the queue and is still open" "grep -qi 'dequeued' '$TMP/err' && grep -qi 'open' '$TMP/err'"
check "it does not print merged" "! grep -qi 'merged' '$TMP/out'"

echo "-- never queued"
seq_reset; put 1 OPEN false
run o/r 5
check "an open PR that is not in the queue is a failure" "[ $rc -eq 1 ]"

echo "-- a lag before the queue shows the PR is tolerated"
seq_reset; put 1 OPEN false; put 2 OPEN true; put 3 MERGED false
PR_WAIT_DEQUEUE_GRACE=5 run o/r 5
check "exit 0" "[ $rc -eq 0 ]"

echo "-- closed"
seq_reset; put 1 CLOSED false
run o/r 5
check "exit 1" "[ $rc -eq 1 ]"
check "it says closed" "grep -qi 'closed' '$TMP/err'"

echo "-- timeout"
seq_reset; put 1 OPEN true
PR_WAIT_TIMEOUT=1 run o/r 5
check "exit 2" "[ $rc -eq 2 ]"
check "it reports the timeout" "grep -qi 'timed out' '$TMP/err'"

echo "-- errors"
seq_reset; put 1 MERGED false; : > "$TMP/seq/fail"
run o/r 5
check "a gh failure exits 2" "[ $rc -eq 2 ]"
check "it shows the gh error" "grep -q 'HTTP 502' '$TMP/err'"
seq_reset; echo '{"data":{"repository":{"pullRequest":null}}}' > "$TMP/seq/1.json"
run o/r 5
check "a missing PR exits 2" "[ $rc -eq 2 ]"
run o/r
check "missing number exits 2" "[ $rc -eq 2 ]"
run r 5
check "a repo without an owner exits 2" "[ $rc -eq 2 ]"
run o/r five
check "a non-numeric PR exits 2" "[ $rc -eq 2 ]"

echo "-- the docs call it"
check "operations.md names the script" "grep -q 'pr-wait-merged' '$REPO/docs/operations.md'"
check "operations.md does not say the queue closes an ejected PR" "! grep -q 'ejected it' '$REPO/docs/operations.md'"
check "autobuild SKILL.md names the script" "grep -q 'pr-wait-merged' '$REPO/claude/skills/autobuild/SKILL.md'"
check "scripts.md and REFERENCE.md list it" "grep -q 'pr-wait-merged' '$REPO/docs/scripts.md' && grep -q 'pr-wait-merged' '$REPO/docs/REFERENCE.md'"

[ "$fail" -eq 0 ] || { echo "pr_wait_merged_test: failures"; exit 1; }
echo "pr_wait_merged_test: all passed"
