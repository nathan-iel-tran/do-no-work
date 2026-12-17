#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SHOW="$ROOT/scripts/claude-review-show.sh"
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"

ok() {
  local name="$1"
  shift
  if "$@"; then
    echo "ok   - $name"
  else
    echo "FAIL - $name"
    fail=1
  fi
}

repo="$TMP/repo"
cr_repo "$repo"
cr_branch "$repo" two src/app.ts src/util.ts
cr_branch "$repo" odd "src/a b.ts" ":(top)x.ts"
HEAD_SHA=$(cd "$repo" && git rev-parse two)
ODD_SHA=$(cd "$repo" && git rev-parse odd)

show() { (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" "$@"); }
refuses() {
  local out
  out=$(show "$@" 2>&1 > /dev/null)
  [ $? -ne 0 ] || return 1
  [ -n "$out" ]
}

REAL=$(cd "$repo" && git diff --text --no-renames main...two)
ok "diff prints the whole pull request diff" test "$(show diff)" = "$REAL"
ok "diff of one changed path prints only that file" bash -c '[ "$(grep -c "^diff --git" <<< "$1")" = 1 ] && grep -q "^diff --git a/src/app.ts" <<< "$1"' _ "$(show diff src/app.ts)"
ok "stat prints a diffstat" bash -c 'grep -q "2 files changed" <<< "$1"' _ "$(show stat)"
ok "log prints the commits with their patches" bash -c 'grep -q "^commit " <<< "$1" && grep -q "^diff --git a/src/app.ts" <<< "$1"' _ "$(show log)"
ok "log indents the commit message, so it cannot start a diff header" bash -c '! grep -q "^diff --git" <<< "$(cd "$2" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$3" bash "$4" log | grep -v "^diff --git a/src/")"' _ "" "$repo" "$HEAD_SHA" "$SHOW"
ok "a path with a space is accepted when it is a changed file" bash -c 'cd "$1" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" bash "$3" diff "src/a b.ts" | grep -q "^diff --git"' _ "$repo" "$ODD_SHA" "$SHOW"
ok "a path that looks like pathspec magic is taken literally" bash -c 'cd "$1" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" bash "$3" diff ":(top)x.ts" | grep -q "^diff --git"' _ "$repo" "$ODD_SHA" "$SHOW"
ok "--help exits 0" bash "$SHOW" --help

planted="$TMP/planted.txt"
ok "replay: git log --output would write author-controlled text to any file" bash -c 'cd "$1" && git log -1 --format=%B --output="$2" two && [ -s "$2" ]' _ "$repo" "$planted"
rm -f "$planted"
ok "--output on diff is refused" refuses diff "--output=$planted"
ok "--output on log is refused" refuses log -1 --format=%B "--output=$planted"
ok "--output on stat is refused" refuses stat "--output=$planted"
ok "nothing was written by any of them" test ! -e "$planted"
ok "--no-index is refused" refuses diff --no-index /dev/null /proc/self/environ
ok "--no-index through log is refused" refuses log --no-index /dev/null /proc/self/environ
ok "an absolute path outside the pull request is refused" refuses diff /proc/self/environ
ok "a path under /proc is refused" refuses diff /proc/1/environ
ok "a home file is refused" refuses diff "$HOME/.gitconfig"
ok "a parent traversal is refused" refuses diff ../../etc/passwd
ok "a file the pull request does not change is refused" refuses diff src/auth/login.ts
ok "a revision argument is refused" refuses diff HEAD~1
ok "a range argument is refused" refuses diff main..two
ok "a short option is refused" refuses diff -p
ok "a long option is refused" refuses diff --text
ok "-- is refused" refuses diff -- src/app.ts
ok "an unknown mode is refused" refuses show HEAD
ok "no mode is refused" refuses
ok "one bad path among good ones refuses the whole call" refuses diff src/app.ts /etc/passwd

bad() { (cd "$repo" && env "$@" bash "$SHOW" diff > /dev/null 2>&1); [ $? -ne 0 ]; }
ok "a base that is an option is refused" bad REVIEW_BASE_REV=--output=/tmp/x REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a base with a space is refused" bad "REVIEW_BASE_REV=main two" REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a head that is not a full commit id is refused" bad REVIEW_BASE_REV=main REVIEW_HEAD_SHA=two
ok "a missing base is refused" bad -u REVIEW_BASE_REV REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a missing head is refused" bad REVIEW_BASE_REV=main -u REVIEW_HEAD_SHA

ok "--help names the chunk mode" bash -c 'bash "$1" --help | grep -q "chunk"' _ "$SHOW"

(
  cd "$repo" || exit 1
  git checkout -q -B multi main
  printf 'line 1\nLINE 2\nline 3\nline 4\nline 5\nline 6\nline 7\nline 9\nline 10\n' > src/app.ts
  git add -A
  git commit -qm multi
  git checkout -q main
)
MULTI_SHA=$(cd "$repo" && git rev-parse multi)
CHEAD="$MULTI_SHA"
CPLAN="$TMP/plan.json"
BAD_SHA=0000000000000000000000000000000000000000

write_plan() {
  jq -n --arg head "$1" '{schema: 1, repo: "o/r", pr: 7, head_sha: $head, base_rev: "main", chunks: [
    {id: "c1", path: "src/app.ts", slices: [{old: [2, 1], new: [2, 1]}, {old: [8, 1], new: [7, 0]}], lines: 3},
    {id: "c2", path: "src/app.ts", slices: [{old: [8, 1], new: [7, 0]}], lines: 1}]}' > "$2"
}
write_plan "$MULTI_SHA" "$CPLAN"

cshow() { (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$CHEAD" REVIEW_CHUNK_PLAN="$CPLAN" bash "$SHOW" chunk "$@"); }
cshow_plan() {
  local plan="$1"
  shift
  (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$CHEAD" REVIEW_CHUNK_PLAN="$plan" bash "$SHOW" chunk "$@")
}
exits2() {
  local want="$1" out err rc
  shift
  err=$("$@" 2>&1 > "$TMP/stdout")
  rc=$?
  out=$(cat "$TMP/stdout")
  [ "$rc" -eq 2 ] && [ -z "$out" ] && grep -q -- "$want" <<< "$err"
}
mutate() { jq -c "$1" "$CPLAN" > "$TMP/mutated.json"; }

REAL_HEADER=$(cd "$repo" && git diff --text --no-renames main...multi -- src/app.ts | sed -n '1,/^+++ /p')
WANT_C1="$REAL_HEADER
@@ -2,1 +2,1 @@
-line 2
+LINE 2
@@ -8,1 +7,0 @@
-line 8"
WANT_C2="$REAL_HEADER
@@ -8,1 +7,0 @@
-line 8"
ok "chunk prints the file header, each slice with its own hunk header, and the real lines" test "$(cshow c1)" = "$WANT_C1"
ok "chunk prints only the slices the chunk names" test "$(cshow c2)" = "$WANT_C2"
ok "chunk starts with the diff --git line of the chunk's path" bash -c '[ "$(head -1 <<< "$1")" = "diff --git a/src/app.ts b/src/app.ts" ]' _ "$(cshow c1)"
TWO_PLAN="$TMP/plan-two.json"
jq -n --arg head "$HEAD_SHA" '{schema: 1, head_sha: $head, chunks: [
  {id: "c1", path: "src/app.ts", slices: [{old: [10, 0], new: [11, 1]}], lines: 1},
  {id: "c2", path: "src/util.ts", slices: [{old: [10, 0], new: [11, 1]}], lines: 1}]}' > "$TWO_PLAN"
TWO_OUT=$(cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" REVIEW_CHUNK_PLAN="$TWO_PLAN" bash "$SHOW" chunk c2)
ok "chunk c2 of a plan with two files prints only the second file" bash -c '[ "$(grep -c "^diff --git" <<< "$1")" = 1 ] && grep -q "^diff --git a/src/util.ts b/src/util.ts$" <<< "$1" && grep -q "^@@ -10,0 +11,1 @@$" <<< "$1" && [ "$(tail -1 <<< "$1")" = "+changed on two" ]' _ "$TWO_OUT"
ok "chunk output is the same on every call" test "$(cshow c1)" = "$(cshow c1)"

ok "diff still prints the whole diff beside a chunk plan" bash -c 'cd "$1" && [ "$(REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" REVIEW_CHUNK_PLAN="$3" bash "$4" diff)" = "$(git diff --text --no-renames main...multi)" ]' _ "$repo" "$MULTI_SHA" "$CPLAN" "$SHOW"

ok "an id with a semicolon is refused" exits2 'not a chunk id' cshow 'c2;id'
ok "an id that is an option is refused" exits2 'not a chunk id' cshow -c2
ok "a path-like id is refused" exits2 'not a chunk id' cshow ../x
ok "an id not in the plan is refused" exits2 'no chunk c99' cshow c99
ok "an id with leading zeros that the plan does not hold is refused" exits2 'no chunk c01' cshow c01
ok "a bare c is refused" exits2 'not a chunk id' cshow c
ok "an upper-case id is refused" exits2 'not a chunk id' cshow C1
ok "an empty id is refused" exits2 'not a chunk id' cshow ""
ok "no id is refused" exits2 'takes one chunk id' cshow
ok "two ids are refused" exits2 'takes one chunk id' cshow c1 c2
ok "an id with a newline is refused" exits2 'not a chunk id' cshow "c1
c2"
ok "no REVIEW_CHUNK_PLAN is refused" bash -c 'exec 2> "$5"; cd "$1" && out=$(env -u REVIEW_CHUNK_PLAN REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" bash "$3" chunk c1); rc=$?; [ "$rc" -eq 2 ] && [ -z "$out" ] && [ -s "$5" ]' _ "$repo" "$MULTI_SHA" "$SHOW" "" "$TMP/norplan.err"
ok "an empty REVIEW_CHUNK_PLAN is refused" exits2 'REVIEW_CHUNK_PLAN is not set' cshow_plan "" c1
ok "an unreadable plan path is refused" exits2 'cannot read the chunk plan' cshow_plan "$TMP/no-such-plan.json" c1
ok "a plan path that is a directory is refused" exits2 'cannot read the chunk plan' cshow_plan "$TMP" c1
printf 'not json' > "$TMP/notjson.json"
ok "a plan that is not JSON is refused" exits2 'not a JSON object' cshow_plan "$TMP/notjson.json" c1
echo '[]' > "$TMP/array.json"
ok "a plan that is not an object is refused" exits2 'not a JSON object' cshow_plan "$TMP/array.json" c1
jq -n --arg head "$MULTI_SHA" '{head_sha: $head}' > "$TMP/nochunks.json"
ok "a plan without chunks is refused" exits2 'no chunk c1' cshow_plan "$TMP/nochunks.json" c1
write_plan "$BAD_SHA" "$TMP/otherhead.json"
ok "a plan for another head commit is refused" exits2 'another head commit' cshow_plan "$TMP/otherhead.json" c1
mutate 'del(.head_sha)'
ok "a plan with no head commit is refused" exits2 'another head commit' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].path = "src/auth/login.ts"'
ok "a chunk path the pull request does not change is refused" exits2 'not a file this pull request changes' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].path = "../../etc/passwd"'
ok "a chunk path outside the repository is refused" exits2 'not a file this pull request changes' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].path = "-p"'
ok "a chunk path that is an option is refused" exits2 'options are not accepted' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].path = "src/app.ts\nsrc/util.ts"'
ok "a chunk path with a newline is refused" exits2 'newline' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].path = 7'
ok "a chunk path that is not a string is refused" exits2 'has no path' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks += [.chunks[0]]'
ok "a chunk id the plan holds twice is refused" exits2 'no chunk c1' cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].new = [50, 1]'
ok "a slice on lines the diff does not have is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].old = [2, 2]'
ok "a slice that runs past the real deleted lines is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0] = {old: [8, 1], new: [2, 1]}'
ok "a slice whose two sides sit in different hunks is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0] = {old: [0, 0], new: [0, 0]}'
ok "a slice with no lines is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].old = [-1, 1]'
ok "a slice with a negative start is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].old = [2, 1.5]'
ok "a slice with a fractional count is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].old = ["2", "1"]'
ok "a slice with string numbers is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0] |= del(.new)'
ok "a slice with a missing side is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices[0].old = [2, 1, 9]'
ok "a slice side with three numbers is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices = "all"'
ok "slices that are not an array are refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0] |= del(.slices)'
ok "a chunk without slices is refused" exits2 "does not match the pull request's diff" cshow_plan "$TMP/mutated.json" c1
mutate '.chunks[0].slices = []'
ok "a chunk with an empty slice list prints only the file header" bash -c '[ "$(cd "$1" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" REVIEW_CHUNK_PLAN="$3" bash "$4" chunk c1)" = "$5" ]' _ "$repo" "$MULTI_SHA" "$TMP/mutated.json" "$SHOW" "$REAL_HEADER"
ok "slices are shown in the order the plan lists them, text taken from the real diff" bash -c 'cd "$1" && jq ".chunks[0].slices |= reverse | .chunks[0].slices[0].old = [8,1]" "$3" > "$5" && out=$(REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" REVIEW_CHUNK_PLAN="$5" bash "$4" chunk c1) && [ "$(grep -n "^-line 8$" <<< "$out" | cut -d: -f1)" -lt "$(grep -n "^-line 2$" <<< "$out" | cut -d: -f1)" ]' _ "$repo" "$MULTI_SHA" "$CPLAN" "$SHOW" "$TMP/reversed.json"

ok "a plan text the real diff does not hold never reaches the output" bash -c '! grep -q "forged" <<< "$(cd "$1" && jq ".chunks[0].forged = \"forged\" | .chunks[0].slices[0].text = \"forged\"" "$3" > "$5" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" REVIEW_CHUNK_PLAN="$5" bash "$4" chunk c1)"' _ "$repo" "$MULTI_SHA" "$CPLAN" "$SHOW" "$TMP/forged.json"
mkdir -p "$TMP/shim"
REAL_GIT=$(command -v git)
cat > "$TMP/shim/git" <<SHIM
#!/bin/bash
echo "\${GH_TOKEN:-unset}:\${CLAUDE_CODE_OAUTH_TOKEN:-unset}:\${GIT_DIR:-unset}" >> "$TMP/gitlog"
exec "$REAL_GIT" "\$@"
SHIM
chmod +x "$TMP/shim/git"
: > "$TMP/gitlog"
(cd "$repo" && PATH="$TMP/shim:$PATH" GH_TOKEN=sekret CLAUDE_CODE_OAUTH_TOKEN=sekret2 GIT_DIR=/elsewhere REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" diff > /dev/null 2>&1)
ok "git is run, but without a token or a GIT_DIR in its environment" bash -c '[ -s "$1" ] && [ -z "$(grep -v "^unset:unset:unset$" "$1")" ]' _ "$TMP/gitlog"

marker="$TMP/fsmonitor-ran"
printf '#!/bin/bash\ntouch "%s"\nexit 0\n' "$marker" > "$TMP/fsmon.sh"
chmod +x "$TMP/fsmon.sh"
(cd "$repo" && git config core.fsmonitor "$TMP/fsmon.sh" && git config core.hooksPath "$TMP/nohooks" && git config diff.external "$TMP/fsmon.sh")
show diff > /dev/null 2>&1
show log > /dev/null 2>&1
cshow c1 > /dev/null 2>&1
ok "a planted fsmonitor, hooks path or external diff does not run" test ! -e "$marker"

[ "$fail" -eq 0 ] && echo "all passed" || { echo "failed"; exit 1; }
