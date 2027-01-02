#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$REPO/tests/stub_lib.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin" "$TMP/fake" "$TMP/scripts"
stub_install "$TMP/bin" gh <<'FAKE'
echo "$*" >> "$FAKE/calls.log"
[ "$1" = api ] || { echo "fake gh: unexpected call: $*" >&2; exit 64; }
case "$2" in
  */pulls/*)
    [ ! -f "$FAKE/pull.fail" ] || { echo "gh: HTTP 502 pull" >&2; exit 1; }
    cat "$FAKE/pull.json"
    ;;
  */actions/artifacts\?*)
    [ ! -f "$FAKE/artifacts.fail" ] || { echo "gh: HTTP 502 Bad Gateway" >&2; exit 1; }
    cat "$FAKE/artifacts.json"
    ;;
  */actions/workflows/*)
    cat "$FAKE/workflow.json"
    ;;
  */actions/runs/*/jobs*)
    id="${2#*/actions/runs/}"
    id="${id%%/*}"
    [ ! -f "$FAKE/jobs-$id.fail" ] || { echo "gh: HTTP 500 jobs" >&2; exit 1; }
    cat "$FAKE/jobs-$id.json"
    ;;
  */actions/runs/*)
    id="${2#*/actions/runs/}"
    [ ! -f "$FAKE/run-$id.fail" ] || { echo "gh: HTTP 500 run" >&2; exit 1; }
    cat "$FAKE/run-$id.json"
    ;;
  *) echo "fake gh: unexpected path: $2" >&2; exit 64 ;;
esac
FAKE
export PATH="$TMP/bin:$PATH" FAKE="$TMP/fake"

cp "$REPO/scripts/ci-tree-dedupe.sh" "$TMP/scripts/ci-tree-dedupe.sh"
cat > "$TMP/scripts/ci-touched-suites.sh" <<'STUB'
#!/bin/bash
cat > "$STUB_STDIN"
[ -z "${STUB_FAIL:-}" ] || exit 3
echo "$STUB_SUITES"
STUB
chmod +x "$TMP/scripts/ci-tree-dedupe.sh" "$TMP/scripts/ci-touched-suites.sh"
export STUB_STDIN="$TMP/stdin"

TD="$TMP/scripts/ci-tree-dedupe.sh"
TREE=3333333333333333333333333333333333333333
UBU='test (ubuntu-latest)'
MAC='test (macos-latest)'

reset() { find "$FAKE" -type f -delete; rm -f "$TMP/gho"; }
skip() { sed -n 's/^skip=//p' "$TMP/out"; }
reason() { sed -n 's/^reason=//p' "$TMP/out"; }
decided() { [ "$rc" -eq 0 ] && [ "$(grep -c '^skip=' "$TMP/out")" = 1 ] && [ "$(grep -c '^reason=' "$TMP/out")" = 1 ]; }

artifact_put() {
  printf '%s\n' "$@" | jq -R -s --arg tree "$TREE" '{total_count: 0, artifacts: (split("\n") | map(select(length > 0)) | map(split(" ") | {name: ("tested-tree-" + $tree), expired: (.[1] == "expired"), workflow_run: {id: (.[0] | tonumber)}}))}' > "$FAKE/artifacts.json"
}
run_put() { printf '{"id": %s, "event": "%s", "workflow_id": %s, "head_repository": {"full_name": "%s"}, "head_sha": "%s", "pull_requests": [{"number": %s}]}\n' "$1" "$2" "${4:-7}" "$3" "${6:-cur}" "${5:-5}" > "$FAKE/run-$1.json"; }
jobs_put() {
  local id="$1"
  shift
  printf '%s\n' "$@" | jq -R -s '{total_count: 0, jobs: (split("\n") | map(select(length > 0)) | map(split("=") | {name: .[0], status: (if .[1] == "running" then "in_progress" else "completed" end), conclusion: (if .[1] == "running" then null else .[1] end)}))}' > "$FAKE/jobs-$id.json"
}
good_run() {
  reset
  echo '{"id": 7}' > "$FAKE/workflow.json"
  echo '{"number": 5, "head": {"sha": "cur"}}' > "$FAKE/pull.json"
  artifact_put "101 live"
  run_put 101 pull_request o/r
  jobs_put 101 "$UBU=success" "$MAC=success"
}
lookup() {
  rc=0
  GITHUB_OUTPUT="$TMP/gho" "$TD" lookup o/r "$TREE" ci.yml 5 "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
}

echo "-- lookup: a hit"
good_run
lookup
check "same-repo pull request run with both jobs green: skip=true" '[ "$(skip)" = true ] && decided'
check "the answer is also written to GITHUB_OUTPUT" 'grep -qx "skip=true" "$TMP/gho"'
check "the artifact is requested by its exact name" 'grep -q "actions/artifacts?name=tested-tree-$TREE" "$FAKE/calls.log"'

echo "-- lookup: a miss"
good_run
artifact_put
lookup
check "no artifact: skip=false" '[ "$(skip)" = false ] && decided'
check "no artifact: no run is read" '! grep -q "actions/runs/" "$FAKE/calls.log"'
good_run
artifact_put "101 expired"
lookup
check "an expired artifact: skip=false" '[ "$(skip)" = false ] && decided'
good_run
jobs_put 101 "$UBU=success" "$MAC=failure"
lookup
check "a red macOS job: skip=false naming it" '[ "$(skip)" = false ] && decided && reason | grep -q "test (macos-latest) failure"'
good_run
jobs_put 101 "$UBU=success" "$MAC=running"
lookup
check "a macOS job still running: skip=false" '[ "$(skip)" = false ] && decided'
good_run
jobs_put 101 "$UBU=success"
lookup
check "a missing job: skip=false" '[ "$(skip)" = false ] && decided && reason | grep -q missing'
good_run
run_put 101 push o/r
lookup
check "a run of another event: skip=false" '[ "$(skip)" = false ] && decided'
good_run
run_put 101 merge_group o/r
lookup
check "a merge group run: skip=false" '[ "$(skip)" = false ] && decided'
good_run
run_put 101 pull_request o/r 8
lookup
check "a run of another workflow: skip=false" '[ "$(skip)" = false ] && decided'
good_run
artifact_put "101 live" "102 live"
run_put 102 pull_request o/r
jobs_put 102 "$UBU=success" "$MAC=success"
jobs_put 101 "$UBU=success" "$MAC=failure"
lookup
check "a second qualifying run is enough" '[ "$(skip)" = true ] && decided'

echo "-- lookup: a run of another pull request is rejected"
good_run
run_put 101 pull_request o/r 7 9
lookup
check "a same-repository run of another pull request: skip=false" '[ "$(skip)" = false ] && decided && reason | grep -q "another pull request"'
check "that run's jobs are never read" '! grep -q "runs/101/jobs" "$FAKE/calls.log"'
good_run
printf '{"id": 101, "event": "pull_request", "workflow_id": 7, "head_repository": {"full_name": "o/r"}, "pull_requests": []}\n' > "$FAKE/run-101.json"
lookup
check "a run with no pull request attached: skip=false" '[ "$(skip)" = false ] && decided'
good_run
bad_pr=0
GITHUB_OUTPUT="$TMP/gho" "$TD" lookup o/r "$TREE" ci.yml x "$UBU" > /dev/null 2>&1 || bad_pr=$?
check "a non-numeric pull request number exits 2" '[ "$bad_pr" = 2 ]'

echo "-- lookup: a run of an older head is rejected"
good_run
run_put 101 pull_request o/r 7 5 old
lookup
check "a run on an older head sha: skip=false naming it" '[ "$(skip)" = false ] && decided && reason | grep -q "not the current head"'
check "an older head run never has its jobs read" '! grep -q "runs/101/jobs" "$FAKE/calls.log"'
good_run
artifact_put "101 live" "102 live"
run_put 101 pull_request o/r 7 5 old
run_put 102 pull_request o/r
jobs_put 102 "$UBU=success" "$MAC=success"
lookup
check "an older run plus a current-head run: skip=true" '[ "$(skip)" = true ] && decided'
good_run
echo '{"number": 5, "head": {"sha": "new"}}' > "$FAKE/pull.json"
lookup
check "the pull request head moved on: skip=false" '[ "$(skip)" = false ] && decided'
good_run
touch "$FAKE/pull.fail"
lookup
check "pull request request fails: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
echo '{"number": 5}' > "$FAKE/pull.json"
lookup
check "a pull request answer with no head sha: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'

echo "-- lookup: a fork run is rejected"
good_run
run_put 101 pull_request evil/r
lookup
check "head repository is a fork: skip=false" '[ "$(skip)" = false ] && decided && reason | grep -q "head repository evil/r"'
check "a fork run never has its jobs read" '! grep -q "runs/101/jobs" "$FAKE/calls.log"'
good_run
echo '{"id": 101, "event": "pull_request", "workflow_id": 7, "head_repository": null, "pull_requests": [{"number": 5}]}' > "$FAKE/run-101.json"
lookup
check "a deleted fork (no head repository): skip=false" '[ "$(skip)" = false ] && decided'

echo "-- lookup: API failures run the tests"
good_run
touch "$FAKE/artifacts.fail"
lookup
check "artifacts request fails: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
touch "$FAKE/run-101.fail"
lookup
check "run request fails: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
touch "$FAKE/jobs-101.fail"
lookup
check "jobs request fails: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
echo '{"message": "nope"}' > "$FAKE/artifacts.json"
lookup
check "an answer with no artifacts list: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
: > "$FAKE/artifacts.json"
lookup
check "an empty answer: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
echo 'not json' > "$FAKE/jobs-101.json"
lookup
check "unreadable jobs: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
good_run
echo '{"id": "x"}' > "$FAKE/workflow.json"
lookup
check "an unreadable workflow id: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'

echo "-- usage"
rc=0
"$TD" lookup o/r "$TREE" ci.yml 5 > /dev/null 2>&1 || rc=$?
check "lookup without a job name exits 2" '[ "$rc" = 2 ]'
rc=0
"$TD" lookup o/r abc ci.yml 5 "$UBU" > /dev/null 2>&1 || rc=$?
check "a short tree exits 2" '[ "$rc" = 2 ]'
rc=0
"$TD" bogus > /dev/null 2>&1 || rc=$?
check "an unknown mode exits 2" '[ "$rc" = 2 ]'
rc=0
"$TD" record extra > /dev/null 2>&1 || rc=$?
check "record with an argument exits 2" '[ "$rc" = 2 ]'

echo "-- record"
G="$TMP/repo"
git init -q "$G"
git -C "$G" config user.email t@example.invalid
git -C "$G" config user.name t
git -C "$G" config commit.gpgsign false
echo base > "$G/a"
git -C "$G" add a
git -C "$G" commit -q -m base
git -C "$G" branch -M main
git -C "$G" checkout -q -b topic
echo topic > "$G/b"
git -C "$G" add b
git -C "$G" commit -q -m topic
git -C "$G" checkout -q main
echo more > "$G/c"
git -C "$G" add c
git -C "$G" commit -q -m more
git -C "$G" merge -q --no-ff topic -m merge
record() {
  rc=0
  (cd "$G" && GITHUB_OUTPUT="$TMP/gho" "$TD" record) > "$TMP/out" 2> "$TMP/err" || rc=$?
}
out_of() { sed -n "s/^$1=//p" "$TMP/out"; }
rm -f "$TMP/gho"
STUB_SUITES=full record
check "a full run on a merge commit records the tree of HEAD" '[ "$(out_of record)" = true ] && [ "$(out_of tree)" = "$(git -C "$G" rev-parse "HEAD^{tree}")" ]'
check "the diff handed to the scope script is HEAD^1..HEAD" '[ "$(sort "$STUB_STDIN" | tr "\n" " ")" = "b " ]'
check "the record is written to GITHUB_OUTPUT" 'grep -q "^record=true" "$TMP/gho"'
STUB_SUITES=ci_workflow_test.sh,pr_size_test.sh record
check "a scoped macOS run is not recorded" '[ "$(out_of record)" = false ] && [ "$rc" = 0 ] && ! grep -q "^tree=" "$TMP/out"'
check "the reason names the scoped suites" 'out_of reason | grep -q "ci_workflow_test.sh"'
STUB_SUITES=full STUB_FAIL=1 record
check "a failing scope script is not recorded" '[ "$(out_of record)" = false ] && [ "$rc" = 0 ]'
git -C "$G" checkout -q --detach HEAD^2
STUB_SUITES=full record
check "a checkout that is not a merge commit is not recorded" '[ "$(out_of record)" = false ] && [ "$rc" = 0 ]'

exit "$fail"
