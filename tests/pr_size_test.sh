#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRS="$REPO/bin/pr-size"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir -p "$TMP/bin" "$TMP/gh" "$TMP/cwd/.github"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
[ -z "${FAKE_GH_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
if [ "${1:-}" = pr ]; then
  [ -z "${FAKE_PR_ERR:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
  [ "$2" = list ] || { echo "gh: unexpected call: $*" >&2; exit 1; }
  head="" state=""
  while [ $# -gt 0 ]; do
    case "$1" in --head) head="$2" ;; --state) state="$2" ;; esac
    shift
  done
  src="${FAKE_PRS:-}"
  [ "$state" = open ] || src="${FAKE_PRS_CLOSED:-}"
  [ -n "$src" ] || src='{}'
  bases="${FAKE_BASES:-}"
  [ -n "$bases" ] || bases='{}'
  jq -c --arg h "$head" --argjson b "$bases" '(.[$h] // []) | map({labels: (. | map({name: .})), baseRefName: ($b[$h] // "main")})' <<<"$src"
  exit 0
fi
path="" paginate=""
for a in "$@"; do
  case "$a" in
    repos/*) path="$a" ;;
    --paginate) paginate=1 ;;
  esac
done
case "$path" in
  repos/o/r/pulls/7/files)
    cat "$FAKE_GH/files1.json"
    if [ -n "$paginate" ] && [ -f "$FAKE_GH/files2.json" ]; then cat "$FAKE_GH/files2.json"; fi
    ;;
  repos/o/r/pulls/7) cat "$FAKE_GH/pull.json" ;;
  repos/o/r/contents/.github/pr-size.conf?ref=*)
    [ -z "${FAKE_CONF_FAIL:-}" ] || { echo "gh: HTTP 500" >&2; exit 1; }
    f="$FAKE_GH/conf_head"
    [ "${path##*ref=}" != BASE0 ] || f="$FAKE_GH/conf_base"
    [ -f "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$f"
    ;;
  *) echo "gh: unexpected call: $*" >&2; exit 1 ;;
esac
FAKE
export PATH="$TMP/bin:$PATH" FAKE_GH="$TMP/gh"
cd "$TMP/cwd"

files_json() {
  printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(length > 0) | split(" ") | {filename: .[2], additions: (.[0] | tonumber), deletions: (.[1] | tonumber)})'
}
conf_file() { printf '%s' "$2" >"$1"; }

ev() {
  local name="$1" want="$2" pat="$3" labels="$4" n="$5"
  shift 5
  if [ -n "${PAGE2-}" ]; then files_json "$PAGE2" >"$TMP/gh/files2.json"; else echo '[]' >"$TMP/gh/files2.json"; fi
  conf_file "$TMP/gh/conf_base" "${BASE_CONF-}"
  conf_file "$TMP/gh/conf_head" "${PR_CONF-}"
  conf_file "$TMP/cwd/.github/pr-size.conf" "${PR_CONF-}"
  [ -z "${NO_BASE_CONF-}" ] || mv "$TMP/gh/conf_base" "$TMP/conf_base.held"
  jq -nc --argjson l "$labels" --argjson c "$n" '{changed_files: $c, labels: ($l | map({name: .})), base: {sha: "BASE0"}, head: {sha: "HEAD0"}}' >"$TMP/gh/pull.json"
  files_json "$@" >"$TMP/gh/files1.json"
  jq -nc --argjson l "${PAYLOAD_LABELS:-[]}" '{repository: {full_name: "o/r"}, pull_request: {number: 7, labels: ($l | map({name: .}))}}' >"$TMP/event.json"
  rc=0
  out="$("$PRS" event "$TMP/event.json" 2>&1)" || rc=$?
  check "$name" "[ \$rc -eq $want ] && grep -q -e '$pat' <<<\"\$out\""
}

echo "-- event: the limit"
ev "300 lines passes" 0 '^pr-size: 300 changed lines, limit 500' '[]' 2 "200 100 bin/x" "0 0 docs/y.md"
ev "exactly the limit passes" 0 '' '[]' 1 "300 200 bin/x"
ev "one over fails and says how to split and override" 1 'Split.*large-pr' '[]' 1 "300 201 bin/x"

echo "-- event: excluded paths"
BASE_CONF='exclude tests/fixtures/*' ev "changelog, openspec change, configured globs and non-ASCII paths are not counted" 0 '^pr-size: 100 changed lines.*2900 lines' '[]' 5 "50 50 bin/x" "900 0 changelog.d/feat-9.md" "800 100 openspec/changes/c/tasks.md" "300 100 tests/fixtures/big.json" "700 0 changelog.d/café.md"
ev "an unlisted fixture path counts" 1 '^pr-size: 610 changed lines' '[]' 2 "10 0 bin/x" "600 0 tests/fixtures/big.json"
ev "only the listed prefixes are excluded" 1 '^pr-size: 610 changed lines' '[]' 2 "10 0 openspec/specs/a/spec.md" "600 0 docs/changelog.d/x.md"

echo "-- event: override label"
ev "label read from the API overrides" 0 'overrid' '["large-pr"]' 1 "900 0 bin/x"
PAYLOAD_LABELS='["large-pr"]' ev "a stale payload label does not override" 1 '' '[]' 1 "900 0 bin/x"
ev "another label does not override" 1 '' '["other"]' 1 "900 0 bin/x"

echo "-- event: test lines have their own cap"
ev "a test-heavy PR under the code cap passes and shows both totals" 0 '^pr-size: 300 changed lines, limit 500, 900 test lines, test limit 1000' '[]' 2 "300 0 bin/x" "800 100 tests/x_test.sh"
ev "a code-heavy PR still fails" 1 'Split.*large-pr' '[]' 2 "501 0 bin/x" "10 0 tests/x_test.sh"
ev "a helper under tests/ counts as code" 1 '^pr-size: 600 changed lines' '[]' 2 "400 0 tests/x_lib.sh" "200 0 bin/x"
ev "a fixture script and the runner under tests/ count as code" 1 '^pr-size: 600 changed lines' '[]' 2 "300 0 tests/x_fixture.sh" "300 0 tests/run-all.sh"
ev "tests over their own cap fail" 1 'test lines.*over' '[]' 1 "1001 0 tests/x_test.sh"
ev "tests exactly at their cap pass" 0 '' '[]' 1 "1000 0 tests/x_test.sh"
ev "the override label lifts the test cap" 0 'overrid' '["large-pr"]' 1 "2000 0 tests/x_test.sh"
ev "the override label lifts the code cap with tests present" 0 'overrid' '["large-pr"]' 2 "900 0 bin/x" "10 0 tests/x_test.sh"
BASE_CONF=$'test lib/*_spec.sh\ntest_limit 50' ev "test globs and test_limit come from the base config" 1 'test limit 50' '[]' 2 "60 0 lib/a_spec.sh" "10 0 bin/x"
PR_CONF='test_limit 99999' ev "a PR that raises the test limit is still held to the base" 1 'test limit 1000' '[]' 1 "1500 0 tests/x_test.sh"
PR_CONF='test *' ev "a PR that declares every path a test is still counted as code" 1 '^pr-size: 900 changed lines' '[]' 1 "900 0 bin/x"
BASE_CONF='test_limit lots' ev "a non-numeric test limit is an error" 2 'test_limit must be a number' '[]' 1 "10 0 bin/x"

echo "-- event: config comes from the base commit"
BASE_CONF=$'# comment\n\nlimit 100' ev "limit comes from the base config" 1 'limit 100' '[]' 1 "150 0 bin/x"
BASE_CONF=$'limit 100\nlabel big-ok' ev "label name comes from the base config" 0 '' '["big-ok"]' 1 "150 0 bin/x"
PR_CONF='exclude *' ev "a PR that adds 'exclude *' is still counted" 1 '^pr-size: 900 changed lines' '[]' 1 "900 0 bin/x"
PR_CONF='limit 99999' ev "a PR that raises the limit is still held to the base limit" 1 'limit 500' '[]' 1 "900 0 bin/x"
PR_CONF='label REVIEWED' ev "a PR that names REVIEWED as the override label gets no override" 1 '' '["REVIEWED"]' 1 "900 0 bin/x"
for bad in REVIEWED Needs-Human ready claimed:eng role:design; do
  BASE_CONF="label $bad" ev "a base config that names $bad as the override label is an error" 2 'reserved' "[\"$bad\"]" 1 "900 0 bin/x"
done
NO_BASE_CONF=1 ev "no config at the base means the defaults" 1 'limit 500' '[]' 1 "501 0 bin/x"
FAKE_CONF_FAIL=1 ev "a config that cannot be read is an error, not the defaults" 2 '500' '[]' 1 "10 0 bin/x"
BASE_CONF='limt 100' ev "an unknown config key is an error, not a pass" 2 'unknown key' '[]' 1 "10 0 bin/x"
BASE_CONF='limit lots' ev "a non-numeric limit is an error" 2 'limit must be a number' '[]' 1 "10 0 bin/x"

echo "-- event: reading the PR"
PAGE2="300 0 bin/y" ev "both pages of the file list are counted" 1 '^pr-size: 600 changed lines' '[]' 2 "300 0 bin/x"
ev "a short file list is an error, not an undercount" 2 'cannot count' '[]' 5 "10 0 bin/x" "10 0 bin/y"
FAKE_GH_FAIL=1 ev "an API failure is an error with its reason" 2 '502' '[]' 1 "10 0 bin/x"
echo '{}' >"$TMP/event.json"
rc=0
out="$("$PRS" event "$TMP/event.json" 2>&1)" || rc=$?
check "a payload without a PR is an error" '[ $rc -eq 2 ]'
rc=0
out="$("$PRS" event "$TMP/nope.json" 2>&1)" || rc=$?
check "a missing payload is an error" '[ $rc -eq 2 ]'

echo "-- local"
W="$TMP/w"
mkdir "$W"
cd "$W"
git init -q -b main .
git config user.email t@example.invalid
git config user.name t
git config commit.gpgsign false
seq 1 300 >old.txt
seq 1 300 >"naïve.txt"
mkdir d
seq 1 50 >d/x.txt
git add -A
git commit -qm base
local_size() {
  rc=0
  out="$("$PRS" local "$@" 2>&1)" || rc=$?
}
git checkout -q -b big
seq 1 600 >src.txt
mkdir -p changelog.d openspec/changes/c
seq 1 700 >changelog.d/feat-1.md
seq 1 700 >openspec/changes/c/tasks.md
seq 1 700 >"changelog.d/café.md"
git add -A
git commit -qm big
local_size main
check "counts the added lines, not the excluded paths (non-ASCII names included)" '[ $rc -eq 1 ] && grep -q "^pr-size: 600 changed lines" <<<"$out"'
check "local over the limit says to split" 'grep -q "Split" <<<"$out"'
git checkout -q main
git checkout -q -b testheavy
mkdir -p tests
seq 1 900 >tests/a_test.sh
seq 1 100 >src.txt
git add -A
git commit -qm testheavy
local_size main
check "local counts tests apart and passes a test-heavy branch" '[ $rc -eq 0 ] && grep -q "^pr-size: 100 changed lines, limit 500, 900 test lines" <<<"$out"'
seq 1 400 >tests/a_lib.sh
seq 1 450 >src.txt
git add -A
git commit -qm helper
local_size main
check "local counts a tests/ helper as code" '[ $rc -eq 1 ] && grep -q "^pr-size: 850 changed lines" <<<"$out"'
git checkout -q main
git checkout -q -b moved
git mv old.txt new.txt
git mv "naïve.txt" "ünï.txt"
git mv d e
git commit -qm move
local_size main
check "a pure rename counts nothing" '[ $rc -eq 0 ] && grep -q "^pr-size: 0 changed lines" <<<"$out"'
sed 's/^5$/five/' new.txt >new.txt.tmp
mv new.txt.tmp new.txt
git commit -qam edit
local_size main
check "a renamed and edited file counts only the edit" '[ $rc -eq 0 ] && grep -q "^pr-size: 2 changed lines" <<<"$out"'
git checkout -q main
git checkout -q -b bin
head -c 5000 /dev/zero >blob.bin
git add -A
git commit -qm blob
local_size main
check "a binary file counts nothing" '[ $rc -eq 0 ] && grep -q "^pr-size: 0 changed lines" <<<"$out"'
git checkout -q main
git checkout -q -b cfgbase
mkdir -p .github
printf 'limit 100\n' >.github/pr-size.conf
git add -A
git commit -qm conf
git checkout -q -b cfgwork
seq 1 150 >src.txt
git add -A
git commit -qm work
local_size cfgbase
check "the limit comes from the base config" '[ $rc -eq 1 ] && grep -q "limit 100" <<<"$out"'
printf 'limit 99999\nexclude *\n' >.github/pr-size.conf
git commit -qam widen
local_size cfgbase
check "a branch that edits the config is still held to the base config" '[ $rc -eq 1 ] && grep -q "limit 100" <<<"$out"'
local_size
check "no base and no origin/HEAD is an error" '[ $rc -eq 2 ]'
git update-ref refs/remotes/origin/main main
git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git checkout -q big
local_size
check "the base defaults to origin/HEAD" '[ $rc -eq 1 ] && grep -q "^pr-size: 600 changed lines" <<<"$out"'
git checkout -q big
FAKE_PRS='{"big":[["large-pr"]]}' local_size main
check "local: the large-pr label on the branch's PR overrides" '[ $rc -eq 0 ] && grep -q overrid <<<"$out"'
FAKE_PRS='{"big":[["other"]]}' local_size main
check "local: a PR without the label stays over" '[ $rc -eq 1 ]'
local_size main
check "local: no PR for the branch stays over" '[ $rc -eq 1 ] && grep -q Split <<<"$out"'
FAKE_PR_ERR=1 local_size main
check "local: a gh failure fails closed and names the cause" '[ $rc -eq 2 ] && grep -q 502 <<<"$out"'
FAKE_PRS_CLOSED='{"big":[["large-pr"]]}' local_size main
check "local: a closed PR carrying the label on a reused branch does not override" '[ $rc -eq 1 ]'
FAKE_PRS='{"big":[["large-pr"],["large-pr"]]}' local_size main
check "local: two open PRs for the branch is an error" '[ $rc -eq 2 ] && grep -q "more than one" <<<"$out"'
git checkout -q -b 120
FAKE_PRS='{"big":[["large-pr"]]}' local_size main
check "local: a numeric branch name is a branch, never a PR number" '[ $rc -eq 1 ]'
FAKE_PRS='{"120":[["large-pr"]]}' local_size main
check "local: a numeric branch name finds its own PR" '[ $rc -eq 0 ]'
git checkout -q big
git branch -q -D 120
git checkout -q moved
FAKE_PR_ERR=1 local_size main
check "local: within the limits gh is not consulted" '[ $rc -eq 0 ]'
git checkout -q main
big_sha="$(git rev-parse big)"
moved_sha="$(git rev-parse moved)"
pp() {
  rc=0
  out="$(env "$@" "$PRS" pre-push 2>&1)" || rc=$?
}
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big
check "pre-push: the first push of an over-limit branch with no PR warns and passes" '[ $rc -eq 0 ] && grep -q "^pr-size: 600 changed lines" <<<"$out" && grep -q "warning" <<<"$out" && grep -q "pr-size / check" <<<"$out"'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_LOCAL_BRANCH=wip PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PRS='{"big":[["large-pr"]]}'
check "pre-push looks the PR up by the remote branch (git push origin wip:big)" '[ $rc -eq 0 ] && grep -q overrid <<<"$out"'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/other FAKE_PRS='{"big":[["large-pr"]]}'
check "pre-push ignores a PR on another branch name (no PR, so a warning)" '[ $rc -eq 0 ] && ! grep -q overrid <<<"$out" && grep -q warning <<<"$out"'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PRS='{"big":[["other"]]}'
check "pre-push: an over-limit PR without the label blocks" '[ $rc -eq 1 ] && grep -q Split <<<"$out"'
pp PRE_COMMIT_TO_REF="$moved_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/moved FAKE_PRS='{"moved":[["other"]]}'
check "pre-push: a PR within the limits passes" '[ $rc -eq 0 ] && ! grep -q warning <<<"$out"'
pp PRE_COMMIT_TO_REF="$moved_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/moved FAKE_PR_ERR=1
check "pre-push: a branch within the limits passes without a working gh" '[ $rc -eq 0 ] && ! grep -q 502 <<<"$out" && grep -q "^pr-size: 2 changed lines" <<<"$out"'
mkdir "$TMP/nogh"
for t in git jq tr; do ln -s "$(command -v $t)" "$TMP/nogh/$t"; done
pp PATH="$TMP/nogh" PRE_COMMIT_TO_REF="$moved_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/moved
check "pre-push: a branch within the limits passes with gh not installed" '[ $rc -eq 0 ] && grep -q "^pr-size: 2 changed lines" <<<"$out"'
git checkout -q -b stackA main
seq 1 600 >stackA.txt
git add -A
git commit -qm stackA
git checkout -q -b stackB
seq 1 100 >stackB.txt
git add -A
git commit -qm stackB
git update-ref refs/remotes/origin/stackA stackA
stack_sha="$(git rev-parse stackB)"
git checkout -q main
pp PRE_COMMIT_TO_REF="$stack_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/stackB FAKE_PRS='{"stackB":[["other"]]}' FAKE_BASES='{"stackB":"stackA"}'
check "pre-push: a stacked PR is counted against its own base, not origin/HEAD" '[ $rc -eq 0 ] && grep -q "^pr-size: 100 changed lines" <<<"$out" && ! grep -q warning <<<"$out"'
pp PRE_COMMIT_TO_REF="$stack_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/stackB
check "pre-push: with no PR the same branch is counted against origin/HEAD" 'grep -q "^pr-size: 700 changed lines" <<<"$out"'
pp PRE_COMMIT_TO_REF="$stack_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/stackB FAKE_PRS='{"stackB":[["other"]]}' FAKE_BASES='{"stackB":"gone"}'
check "pre-push: a PR base with no remote ref is an error" '[ $rc -eq 2 ] && grep -q "origin/gone" <<<"$out"'
git checkout -q -b labcfg main
mkdir -p .github
printf 'label big-ok\n' >.github/pr-size.conf
git add -A
git commit -qm labcfg
git update-ref refs/remotes/origin/labcfg labcfg
git checkout -q main
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PRS='{"big":[["big-ok"]]}' FAKE_BASES='{"big":"labcfg"}'
check "pre-push: the override label comes from the PR base's config" '[ $rc -eq 0 ] && grep -q "big-ok. label" <<<"$out"'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PRS='{"big":[["large-pr"]]}' FAKE_BASES='{"big":"labcfg"}'
check "pre-push: the default label does not override when the base config renames it" '[ $rc -eq 1 ]'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PRS='{"big":[["large-pr"],["large-pr"]]}'
check "pre-push: two open PRs for the branch is an error" '[ $rc -eq 2 ] && grep -q "more than one" <<<"$out"'
pp PRE_COMMIT_TO_REF="$big_sha" PRE_COMMIT_REMOTE_BRANCH=refs/heads/big FAKE_PR_ERR=1
check "pre-push: a gh failure is an error, never a pass" '[ $rc -eq 2 ] && grep -q 502 <<<"$out"'
pp PRE_COMMIT_TO_REF=0000000000000000000000000000000000000000 PRE_COMMIT_REMOTE_BRANCH=refs/heads/big
check "pre-push: an all-zero sha is an error" '[ $rc -eq 2 ]'
pp PRE_COMMIT_LOCAL_BRANCH=refs/heads/big
check "pre-push without the pushed sha is an error" '[ $rc -eq 2 ] && grep -q PRE_COMMIT_TO_REF <<<"$out"'
git checkout -q big
local_size nope
check "an unknown base is an error" '[ $rc -eq 2 ]'
rc=0
"$PRS" bogus >/dev/null 2>&1 || rc=$?
check "an unknown mode exits 2" '[ $rc -eq 2 ]'

cd "$REPO"
hook="$(awk '/- id: pr-size/{f=1;next} f&&/^      - id:/{f=0} f' .pre-commit-config.yaml)"
check "the pre-push hook entry runs pr-size pre-push at the pre-push stage" 'grep -q "entry: bin/pr-size" <<<"$hook" && grep -q "args: \[pre-push\]" <<<"$hook" && grep -q "stages: \[pre-push\]" <<<"$hook"'
check "the pre-push hook runs on every push without filenames" 'grep -q "always_run: true" <<<"$hook" && grep -q "pass_filenames: false" <<<"$hook"'
check "pre-push hook types are installed by default" 'grep -q "^default_install_hook_types: \[pre-commit, pre-push\]" .pre-commit-config.yaml'
mv "$TMP" "$HOME/.trash/pr_size_test.$$" 2>/dev/null || true
exit $fail
