#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRS="$REPO/bin/pr-size"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin" "$TMP/gh" "$TMP/cwd"
cat >"$TMP/bin/gh" <<'FAKE'
#!/bin/bash
[ -z "${FAKE_GH_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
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
  *) echo "gh: unexpected call: $*" >&2; exit 1 ;;
esac
FAKE
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH" FAKE_GH="$TMP/gh"
cd "$TMP/cwd"

files_json() {
  printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(length > 0) | split(" ") | {filename: .[2], additions: (.[0] | tonumber), deletions: (.[1] | tonumber)})'
}
pull() {
  jq -nc --argjson l "$1" --argjson c "$2" '{changed_files: $c, labels: ($l | map({name: .}))}' >"$TMP/gh/pull.json"
}
setup() {
  local labels="$1" n="$2"
  shift 2
  echo '[]' >"$TMP/gh/files2.json"
  unset PR_SIZE_CONF FAKE_GH_FAIL
  pull "$labels" "$n"
  files_json "$@" >"$TMP/gh/files1.json"
}
event() {
  local payload_labels="${1:-[]}"
  jq -nc --argjson l "$payload_labels" '{repository: {full_name: "o/r"}, pull_request: {number: 7, labels: ($l | map({name: .}))}}' >"$TMP/event.json"
  rc=0
  out="$("$PRS" event "$TMP/event.json" 2>&1)" || rc=$?
}

echo "-- event: the limit"
setup '[]' 2 "200 100 bin/x" "0 0 docs/y.md"
event
check "300 lines passes" '[ $rc -eq 0 ] && grep -q "^pr-size: 300 changed lines" <<<"$out" && grep -q "limit 500" <<<"$out"'
setup '[]' 1 "300 200 bin/x"
event
check "exactly the limit passes" '[ $rc -eq 0 ]'
setup '[]' 1 "300 201 bin/x"
event
check "one over fails" '[ $rc -eq 1 ] && grep -q "^pr-size: 501 changed lines" <<<"$out"'
check "the failure says how to split and override" 'grep -q "Split" <<<"$out" && grep -q "large-pr" <<<"$out"'

echo "-- event: excluded paths"
setup '[]' 4 "50 50 bin/x" "900 0 changelog.d/feat-9.md" "800 100 openspec/changes/c/tasks.md" "300 100 tests/fixtures/big.json"
printf 'exclude tests/fixtures/*\n' >"$TMP/conf"
export PR_SIZE_CONF="$TMP/conf"
event
check "changelog, openspec change and configured globs are not counted" '[ $rc -eq 0 ] && grep -q "^pr-size: 100 changed lines" <<<"$out" && grep -q "2200 lines" <<<"$out"'
setup '[]' 2 "10 0 bin/x" "600 0 tests/fixtures/big.json"
event
check "an unlisted fixture path counts" '[ $rc -eq 1 ]'
setup '[]' 2 "10 0 openspec/specs/a/spec.md" "600 0 docs/changelog.d/x.md"
event
check "only the listed prefixes are excluded" '[ $rc -eq 1 ] && grep -q "^pr-size: 610 changed lines" <<<"$out"'

echo "-- event: override label"
setup '["large-pr"]' 1 "900 0 bin/x"
event
check "label read from the API overrides" '[ $rc -eq 0 ] && grep -q "^pr-size: 900 changed lines" <<<"$out" && grep -q "large-pr" <<<"$out" && grep -qi "overrid" <<<"$out"'
setup '[]' 1 "900 0 bin/x"
event '["large-pr"]'
check "a stale payload label does not override" '[ $rc -eq 1 ]'
setup '["other"]' 1 "900 0 bin/x"
event
check "another label does not override" '[ $rc -eq 1 ]'

echo "-- event: config"
setup '[]' 1 "150 0 bin/x"
printf '# comment\n\nlimit 100\n' >"$TMP/conf"
export PR_SIZE_CONF="$TMP/conf"
event
check "limit comes from the config" '[ $rc -eq 1 ] && grep -q "limit 100" <<<"$out"'
setup '["big-ok"]' 1 "150 0 bin/x"
printf 'limit 100\nlabel big-ok\n' >"$TMP/conf"
export PR_SIZE_CONF="$TMP/conf"
event
check "label name comes from the config" '[ $rc -eq 0 ]'
printf 'limt 100\n' >"$TMP/conf"
event
check "an unknown config key is an error, not a pass" '[ $rc -eq 2 ] && grep -q "unknown key" <<<"$out"'
printf 'limit lots\n' >"$TMP/conf"
event
check "a non-numeric limit is an error" '[ $rc -eq 2 ]'
export PR_SIZE_CONF="$TMP/missing.conf"
event
check "a named config that does not exist is an error" '[ $rc -eq 2 ]'
unset PR_SIZE_CONF
setup '[]' 1 "501 0 bin/x"
event
check "no config file means the defaults" '[ $rc -eq 1 ] && grep -q "limit 500" <<<"$out"'

echo "-- event: reading the PR"
setup '[]' 2 "300 0 bin/x"
files_json "300 0 bin/y" >"$TMP/gh/files2.json"
event
check "both pages of the file list are counted" '[ $rc -eq 1 ] && grep -q "^pr-size: 600 changed lines" <<<"$out"'
setup '[]' 5 "10 0 bin/x" "10 0 bin/y"
event
check "a short file list is an error, not an undercount" '[ $rc -eq 2 ] && grep -q "cannot count" <<<"$out"'
setup '[]' 1 "10 0 bin/x"
export FAKE_GH_FAIL=1
event
check "an API failure is an error with its reason" '[ $rc -eq 2 ] && grep -q "502" <<<"$out"'
unset FAKE_GH_FAIL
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
git add -A
git commit -qm big
local_size main
check "counts the added lines, not the excluded paths" '[ $rc -eq 1 ] && grep -q "^pr-size: 600 changed lines" <<<"$out"'
check "local over the limit says to split" 'grep -q "Split" <<<"$out"'
git checkout -q main
git checkout -q -b moved
git mv old.txt new.txt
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
local_size
check "no base and no origin/HEAD is an error" '[ $rc -eq 2 ]'
git update-ref refs/remotes/origin/main main
git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git checkout -q big
local_size
check "the base defaults to origin/HEAD" '[ $rc -eq 1 ] && grep -q "^pr-size: 600 changed lines" <<<"$out"'
local_size nope
check "an unknown base is an error" '[ $rc -eq 2 ]'
rc=0
"$PRS" bogus >/dev/null 2>&1 || rc=$?
check "an unknown mode exits 2" '[ $rc -eq 2 ]'

cd "$REPO"
mv "$TMP" "$HOME/.trash/pr_size_test.$$" 2>/dev/null || true
exit $fail
