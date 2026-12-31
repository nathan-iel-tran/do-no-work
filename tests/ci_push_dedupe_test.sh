#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin" "$TMP/fake"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE/calls.log"
[ "$1" = api ] || { echo "fake gh: unexpected call: $*" >&2; exit 64; }
case "$2" in
  */actions/runs/*/jobs*)
    id="${2#*/actions/runs/}"
    id="${id%%/*}"
    [ ! -f "$FAKE/jobs-$id.fail" ] || { echo "gh: HTTP 500 jobs" >&2; exit 1; }
    cat "$FAKE/jobs-$id.json"
    ;;
  */actions/workflows/*/runs\?*)
    [ ! -f "$FAKE/runs.fail" ] || { echo "gh: HTTP 502 Bad Gateway" >&2; exit 1; }
    cat "$FAKE/runs.json"
    ;;
  */actions/caches\?*)
    [ ! -f "$FAKE/caches.fail" ] || { echo "gh: HTTP 403 Forbidden" >&2; exit 1; }
    k="${2#*key=}"
    k="${k%%&*}"
    cat "$FAKE/caches-$k.json"
    ;;
  *) echo "fake gh: unexpected path: $2" >&2; exit 64 ;;
esac
FAKE
export PATH="$TMP/bin:$PATH" FAKE="$TMP/fake"

DD="$REPO/scripts/ci-push-dedupe.sh"
SHA=1111111111111111111111111111111111111111
OTHER=2222222222222222222222222222222222222222
UBU='test (ubuntu-latest)'
MAC='test (macos-latest)'

reset() { find "$FAKE" -type f -delete; rm -f "$TMP/gho"; }
runs_put() {
  printf '%s\n' "$@" | jq -R -s '{total_count: 0, workflow_runs: (split("\n") | map(select(length > 0)) | map(split(" ") | {id: (.[0] | tonumber), event: .[1], head_sha: .[2], status: .[3], path: ".github/workflows/ci.yml"}))}' > "$FAKE/runs.json"
}
jobs_put() {
  local id="$1"
  shift
  printf '%s\n' "$@" | jq -R -s '{total_count: 0, jobs: (split("\n") | map(select(length > 0)) | map(split("=") | {name: .[0], status: (if .[1] == "running" then "in_progress" else "completed" end), conclusion: (if .[1] == "running" then null else .[1] end)}))}' > "$FAKE/jobs-$id.json"
}
run() {
  rc=0
  GITHUB_OUTPUT="$TMP/gho" "$DD" o/r "$SHA" ci.yml "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
}
REF=refs/heads/main
K1=dnw-drive-Linux-X64-github-hosted-0123abc
K2=dnw-drive-macOS-ARM64-self-hosted-0123abc
caches_put() {
  local query="$1"
  shift
  printf '%s\n' "$@" | jq -R -s '{total_count: 0, actions_caches: (split("\n") | map(select(length > 0)) | map({key: ., ref: "refs/heads/main", version: "v1"}))}' > "$FAKE/caches-$query.json"
}
caches_both() { caches_put "$K1" "$K1"; caches_put "$K2" "$K2"; }
run_cache() {
  rc=0
  GITHUB_OUTPUT="$TMP/gho" "$DD" --cache-ref "$REF" --cache-key "$K1" --cache-key "$K2" o/r "$SHA" ci.yml "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
}
green_group() {
  reset
  runs_put "101 merge_group $SHA completed"
  jobs_put 101 "$UBU=success" "$MAC=success"
}
skip() { sed -n 's/^skip=//p' "$TMP/out"; }
reason() { sed -n 's/^reason=//p' "$TMP/out"; }
decided() { [ "$rc" -eq 0 ] && [ "$(grep -c '^skip=' "$TMP/out")" = 1 ] && [ "$(grep -c '^reason=' "$TMP/out")" = 1 ]; }

echo "-- the merge group passed this SHA"
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "gitleaks=success" "$UBU=success" "windows=success" "$MAC=success" "public-safety=success"
run
check "skip=true" '[ "$(skip)" = true ]'
check "it exits 0 and prints one skip line and one reason line" decided
check "it writes the same two lines to GITHUB_OUTPUT" 'grep -qx "skip=true" "$TMP/gho" && grep -q "^reason=" "$TMP/gho"'
check "the reason names the run" 'reason | grep -q 101'
check "it asked for merge_group runs of the workflow on this SHA" 'grep -q "actions/workflows/ci.yml/runs?" "$FAKE/calls.log" && grep -q "event=merge_group" "$FAKE/calls.log" && grep -q "head_sha=$SHA" "$FAKE/calls.log"'
check "it read the jobs of that run" 'grep -q "actions/runs/101/jobs" "$FAKE/calls.log"'
check "it read only the latest attempt, so an old green attempt of a rerun does not count" 'grep -q "actions/runs/101/jobs?filter=latest" "$FAKE/calls.log"'
check "nothing but the two lines goes to stdout" '[ "$(grep -c . "$TMP/out")" = 2 ]'

echo "-- an unnamed job (windows) is still running"
reset
runs_put "101 merge_group $SHA in_progress"
jobs_put 101 "$UBU=success" "$MAC=success" "windows=running"
run
check "skip=true: only the named jobs count" '[ "$(skip)" = true ]'

echo "-- GITHUB_OUTPUT unset"
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
rc=0
env -u GITHUB_OUTPUT "$DD" o/r "$SHA" ci.yml "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "it still prints the decision and exits 0" '[ "$rc" -eq 0 ] && [ "$(skip)" = true ]'

echo "-- no merge group run"
reset
runs_put
run
check "skip=false" '[ "$(skip)" = false ]'
check "exit 0 with both lines" decided
check "the reason says there is no merge group run" 'reason | grep -qi "no merge_group run"'
check "it read no jobs" '! grep -q "/jobs" "$FAKE/calls.log"'
check "no warning: this is the normal case for a commit that reached main another way" '! grep -q "::warning" "$TMP/err"'

echo "-- a named job did not succeed"
for state in failure cancelled skipped timed_out running neutral; do
  reset
  runs_put "101 merge_group $SHA completed"
  jobs_put 101 "$UBU=success" "$MAC=$state"
  run
  check "macOS $state: skip=false" '[ "$(skip)" = false ] && decided'
  check "macOS $state: the reason names the job" 'reason | grep -qF "$MAC"'
done
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=failure" "$MAC=success"
run
check "Ubuntu failure: skip=false" '[ "$(skip)" = false ]'

echo "-- a named job is missing or only looks like one"
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "windows=success" "gitleaks=success"
run
check "no macOS job: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC extra=success" "xtest (macos-latest)=success"
run
check "names must match exactly: skip=false" '[ "$(skip)" = false ]'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101
run
check "a run with no jobs: skip=false" '[ "$(skip)" = false ]'

echo "-- a run that is not for this SHA and event"
reset
runs_put "101 merge_group $OTHER completed"
jobs_put 101 "$UBU=success" "$MAC=success"
run
check "the API returned another SHA: skip=false, and its jobs are not read" '[ "$(skip)" = false ] && ! grep -q "/jobs" "$FAKE/calls.log"'
for ev in pull_request push workflow_dispatch; do
  reset
  runs_put "101 $ev $SHA completed"
  jobs_put 101 "$UBU=success" "$MAC=success"
  run
  check "a $ev run on this SHA does not count" '[ "$(skip)" = false ] && ! grep -q "/jobs" "$FAKE/calls.log"'
done

echo "-- stacked merge groups: the push lands the head of the last group"
reset
runs_put "201 merge_group $OTHER completed" "202 merge_group $SHA completed"
jobs_put 201 "$UBU=success" "$MAC=success"
jobs_put 202 "$UBU=success" "$MAC=success"
run
check "an earlier group and the pushed head both green: skip=true on the pushed head's run" '[ "$(skip)" = true ] && reason | grep -q 202 && ! grep -q "runs/201/jobs" "$FAKE/calls.log"'
reset
runs_put "201 merge_group $OTHER completed" "202 merge_group $SHA completed"
jobs_put 201 "$UBU=success" "$MAC=success"
jobs_put 202 "$UBU=success" "$MAC=failure"
run
check "an earlier group is green but the pushed head's run is red: skip=false" '[ "$(skip)" = false ] && ! grep -q "runs/201/jobs" "$FAKE/calls.log"'

echo "-- several runs"
reset
runs_put "101 merge_group $SHA completed" "102 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=failure"
jobs_put 102 "$UBU=success" "$MAC=success"
run
check "the first red and the second green: skip=true" '[ "$(skip)" = true ] && reason | grep -q 102'
reset
runs_put "101 merge_group $SHA completed" "102 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
jobs_put 102 "$UBU=failure" "$MAC=failure"
run
check "the first green and the second red: skip=true" '[ "$(skip)" = true ]'
reset
runs_put "101 merge_group $SHA completed" "102 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=failure"
jobs_put 102 "$UBU=failure" "$MAC=success"
run
check "no single run has both green: skip=false" '[ "$(skip)" = false ]'

echo "-- the API cannot be read: never skip"
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
: > "$FAKE/runs.fail"
run
check "listing runs fails: skip=false, exit 0" '[ "$(skip)" = false ] && decided'
check "it writes a warning with the failure" 'grep -q "^::warning" "$TMP/err" && grep -q "502" "$TMP/err"'
check "the reason says it could not verify" 'reason | grep -qi "cannot verify"'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
: > "$FAKE/jobs-101.fail"
run
check "reading jobs fails: skip=false, exit 0" '[ "$(skip)" = false ] && decided'
check "it writes a warning" 'grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed" "102 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
jobs_put 102 "$UBU=success" "$MAC=success"
: > "$FAKE/jobs-101.fail"
run
check "one run's jobs unreadable: skip=false even though another run is green" '[ "$(skip)" = false ] && decided'
reset
echo 'not json' > "$FAKE/runs.json"
run
check "runs output is not JSON: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
echo '{"message":"Not Found"}' > "$FAKE/runs.json"
run
check "runs output has no workflow_runs list: skip=false with a warning" '[ "$(skip)" = false ] && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
echo '<html>' > "$FAKE/jobs-101.json"
run
check "jobs output is not JSON: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
echo '{"message":"Not Found"}' > "$FAKE/jobs-101.json"
run
check "jobs output has no jobs list: skip=false with a warning" '[ "$(skip)" = false ] && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
echo '{"jobs":[{"name":"test (ubuntu-latest)","conclusion":"success"},"x"]}' > "$FAKE/jobs-101.json"
run
check "jobs output with an unexpected element: skip=false" '[ "$(skip)" = false ]'
reset
: > "$FAKE/runs.json"
run
check "runs output is empty: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
printf ' \n\n' > "$FAKE/runs.json"
run
check "runs output is only whitespace: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
: > "$FAKE/jobs-101.json"
run
check "jobs output is empty: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
printf ' \n\n' > "$FAKE/jobs-101.json"
run
check "jobs output is only whitespace: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
reset
runs_put "101 merge_group $SHA completed"
printf '%s\n' '{"jobs":[]}' > "$FAKE/jobs-101.json"
run
check "jobs list is empty: skip=false, no named job is green" '[ "$(skip)" = false ] && reason | grep -q missing'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$UBU=success"
run
check "the same name twice does not stand in for the other name" '[ "$(skip)" = false ]'

echo "-- the check cannot be made"
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success"
rc=0
mkdir "$TMP/nomktemp"
printf 'exit 1\n' | stub_install "$TMP/nomktemp" mktemp
PATH="$TMP/nomktemp:$PATH" GITHUB_OUTPUT="$TMP/gho" "$DD" o/r "$SHA" ci.yml "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "no temp directory: skip=false, exit 0, warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
check "it did not call the API" '[ ! -f "$FAKE/calls.log" ]'
mkdir "$TMP/nojq"
for tool in mktemp grep sed tr cat; do ln -s "$(command -v "$tool")" "$TMP/nojq/$tool"; done
ln -s "$TMP/bin/gh" "$TMP/nojq/gh"
rc=0
PATH="$TMP/nojq" GITHUB_OUTPUT="$TMP/gho" /bin/bash "$DD" o/r "$SHA" ci.yml "$UBU" "$MAC" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "jq is not installed: skip=false, exit 0, warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
check "it did not call the API either" '[ ! -f "$FAKE/calls.log" ]'

echo "-- main must hold the caches the tests would save"
green_group
caches_both
run_cache
check "main has both caches: skip=true" '[ "$(skip)" = true ] && decided'
check "it asked for the caches of that ref, one key at a time" 'grep -q "actions/caches?ref=$REF&key=$K1" "$FAKE/calls.log" && grep -q "actions/caches?ref=$REF&key=$K2" "$FAKE/calls.log"'
check "without --cache-ref it never asked for a cache" ': > "$FAKE/calls.log"; run; [ "$(skip)" = true ] && ! grep -q "actions/caches" "$FAKE/calls.log"'
green_group
caches_put "$K1" "$K1"
caches_put "$K2"
run_cache
check "the macOS cache is missing (an earlier push run was cancelled before it saved): skip=false, reason names it" '[ "$(skip)" = false ] && decided && reason | grep -q "$K2" && ! grep -q "^::warning" "$TMP/err"'
green_group
caches_put "$K1"
caches_put "$K2" "$K2"
run_cache
check "the Linux cache is missing: skip=false, reason names it" '[ "$(skip)" = false ] && reason | grep -q "$K1"'
green_group
caches_put "$K1" "$K1-extra" "other-key"
caches_put "$K2" "$K2"
run_cache
check "a longer key that only starts like it does not count: skip=false" '[ "$(skip)" = false ]'
green_group
caches_put "$K1" "$K1" "$K1"
caches_put "$K2" "$K2"
run_cache
check "two entries of one key (two versions): skip=true" '[ "$(skip)" = true ]'
green_group
caches_both
: > "$FAKE/caches.fail"
run_cache
check "the cache list cannot be read: skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
for body in '' '   ' 'not json' '{"message":"Not Found"}' '{"actions_caches":"x"}' '{"actions_caches":["x"]}' '{"actions_caches":null}'; do
  green_group
  printf '%s\n' "$body" > "$FAKE/caches-$K1.json"
  caches_put "$K2" "$K2"
  run_cache
  check "cache list body '$body': skip=false with a warning" '[ "$(skip)" = false ] && decided && grep -q "^::warning" "$TMP/err"'
done
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=failure"
caches_both
run_cache
check "a red merge group: skip=false and no cache list was fetched" '[ "$(skip)" = false ] && ! grep -q "actions/caches" "$FAKE/calls.log"'

echo "-- a scoped macOS pass in the merge group never skips the push (job names as ci.yml passes them)"
WF_NAMES=()
while IFS= read -r name; do
  WF_NAMES+=("$name")
done < <(grep 'scripts/ci-push-dedupe.sh ' "$REPO/.github/workflows/ci.yml" | grep -o "'[^']*'" | tr -d "'")
FULL1='shard (macos-latest 1/2)'
FULL2='shard (macos-latest 2/2)'
run_wf() {
  rc=0
  GITHUB_OUTPUT="$TMP/gho" "$DD" o/r "$SHA" ci.yml "${WF_NAMES[@]}" > "$TMP/out" 2> "$TMP/err" || rc=$?
}
check "ci.yml's call names the two required checks and the two full macOS shards" '[ "${#WF_NAMES[@]}" -eq 4 ] && [ "${WF_NAMES[0]}" = "$UBU" ] && [ "${WF_NAMES[1]}" = "$MAC" ] && [ "${WF_NAMES[2]}" = "$FULL1" ] && [ "${WF_NAMES[3]}" = "$FULL2" ]'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "$FULL1=success" "$FULL2=success"
run_wf
check "a full macOS merge group run (both /2 shards green): skip=true" '[ "$(skip)" = true ] && decided'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "shard (macos-latest 1/1)=success" "shard (ubuntu-latest 1/4)=success"
run_wf
check "a scoped macOS pass (shard 1/1) with both checks green: skip=false" '[ "$(skip)" = false ] && decided'
check "the reason names the missing full shard" 'grep -qF "$FULL1 missing" "$TMP/out"'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "shard (ubuntu-latest 1/4)=success"
run_wf
check "a prose-only group (no macOS shard at all) with both checks green: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "$FULL1=success" "$FULL2=failure"
run_wf
check "a full group whose second macOS shard is red: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "$FULL1=skipped" "$FULL2=skipped"
run_wf
check "a group the tree dedupe skipped (shards skipped): skip=false, the push runs the full set" '[ "$(skip)" = false ] && decided'

reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=cancelled" "$FULL1=cancelled" "$FULL2=cancelled"
run_wf
check "a merge group run whose macOS shards were cancelled: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "101 merge_group $SHA completed"
jobs_put 101 "$UBU=success" "$MAC=success" "$FULL1=success" "$FULL2=cancelled"
run_wf
check "a merge group run with one cancelled full shard: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "100 push $SHA completed" "101 push $SHA completed"
jobs_put 100 "$UBU=success" "$MAC=success" "$FULL1=success" "$FULL2=success"
jobs_put 101 "$UBU=success" "$MAC=cancelled" "$FULL1=cancelled" "$FULL2=cancelled"
run_wf
check "an earlier push run on the same sha, green or cancelled, is never a merge group pass: skip=false" '[ "$(skip)" = false ] && decided'
reset
runs_put "101 merge_group $SHA completed" "102 merge_group $OTHER completed"
jobs_put 101 "$UBU=success" "$MAC=cancelled" "$FULL1=cancelled" "$FULL2=cancelled"
jobs_put 102 "$UBU=success" "$MAC=success" "$FULL1=success" "$FULL2=success"
run_wf
check "a green full run on another sha never vouches for this one: skip=false" '[ "$(skip)" = false ] && decided'

echo "-- arguments"
reset
rc=0; "$DD" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "no arguments: exit 2 and no skip line" '[ "$rc" -eq 2 ] && ! grep -q "^skip=" "$TMP/out"'
rc=0; "$DD" o/r "$SHA" ci.yml > "$TMP/out" 2> "$TMP/err" || rc=$?
check "no job names: exit 2" '[ "$rc" -eq 2 ] && ! grep -q "^skip=" "$TMP/out"'
rc=0; "$DD" o/r abc123 ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "a SHA that is not 40 hex characters: exit 2" '[ "$rc" -eq 2 ]'
rc=0; "$DD" 'o/r;x' "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "a repo that is not owner/name: exit 2" '[ "$rc" -eq 2 ]'
rc=0; "$DD" o/r "$SHA" 'ci.yml?x=1' "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "a workflow file with a query string: exit 2" '[ "$rc" -eq 2 ]'
rc=0; "$DD" --cache-ref "$REF" o/r "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "--cache-ref without --cache-key: exit 2" '[ "$rc" -eq 2 ] && ! grep -q "^skip=" "$TMP/out"'
rc=0; "$DD" --cache-key "$K1" o/r "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "--cache-key without --cache-ref: exit 2" '[ "$rc" -eq 2 ]'
for badref in main refs/tags/v1 'refs/heads/a b' 'refs/heads/x;y'; do
  rc=0; "$DD" --cache-ref "$badref" --cache-key "$K1" o/r "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
  check "a ref that is not a branch ref ($badref): exit 2" '[ "$rc" -eq 2 ]'
done
rc=0; "$DD" --cache-ref "$REF" --cache-key 'a b;c' o/r "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "a key with a space or a semicolon: exit 2" '[ "$rc" -eq 2 ]'
rc=0; "$DD" --cache-ref > "$TMP/out" 2> "$TMP/err" || rc=$?
check "--cache-ref with no value: exit 2" '[ "$rc" -eq 2 ]'
rc=0; "$DD" --bogus o/r "$SHA" ci.yml "$UBU" > "$TMP/out" 2> "$TMP/err" || rc=$?
check "an unknown option: exit 2" '[ "$rc" -eq 2 ]'
check "none of those called the API" '[ ! -f "$FAKE/calls.log" ]'

if [ "$fail" -ne 0 ]; then
  exit 1
fi
