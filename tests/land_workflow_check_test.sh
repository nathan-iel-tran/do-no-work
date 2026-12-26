#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHK="$REPO/claude/skills/land/workflow-check.py"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

PLAIN_BASE="name: ci
on:
  push:
permissions:
  contents: read
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@$A
      - uses: acme/tool@$A
      - run: make test
      - run: |
          echo one
          echo two"
MATRIX_BASE="name: ci
jobs:
  build:
    strategy:
      matrix:
        os: [a]
    runs-on: \${{ matrix.os }}
    steps:
      - run: make test"
BLOCK_BASE="jobs:
  build:
    strategy:
      matrix:
        os: [a]
    runs-on:
      - ubuntu-latest
    steps:
      - run: make test"
LITERAL_BASE="jobs:
  build:
    strategy:
      matrix:
        os: [a]
    runs-on: ubuntu-latest
    steps:
      - run: make test"
BASE=$PLAIN_BASE

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }

edit() {
  local l out=""
  while IFS= read -r l; do
    if [ "$l" = "$1" ]; then [ -z "$2" ] || out="$out$2"$'\n'; else out="$out$l"$'\n'; fi
  done <<<"$BASE"
  printf '%s' "$out"
}

entry() {
  local patch adds dels
  printf '%s\n' "$1" >"$tmp/base"
  printf '%s' "$2" >"$tmp/head"
  [ -n "$(tail -c1 "$tmp/head")" ] && echo >>"$tmp/head"
  patch=$(diff -U3 "$tmp/base" "$tmp/head" | tail -n +3)
  adds=$(printf '%s\n' "$patch" | grep -c '^+')
  dels=$(printf '%s\n' "$patch" | grep -c '^-')
  jq -n --arg p "$patch" --argjson a "$adds" --argjson d "$dels" '{filename:".github/workflows/ci.yml",status:"modified",additions:$a,deletions:$d,patch:$p}' >"$tmp/entry.json"
}

run() { OUT=$(python3 -I "$CHK" "$tmp/entry.json" "$tmp/base" "$tmp/head" repoowner "${1:-}" 2>&1); RC=$?; }

verdict() {
  if [ "$2" = pass ]; then
    [ "$RC" = 0 ] && [ -z "$OUT" ] && ok "$1" || bad "$1" "rc=$RC $OUT"
  else
    [ "$RC" != 0 ] && grep -qiF -- "$2" <<<"$OUT" && ok "$1" || bad "$1" "want '$2', rc=$RC: $OUT"
  fi
}

t() { entry "$BASE" "$3"; run "${4:-}"; verdict "$1" "$2"; }

CACHE="      - uses: actions/cache@$A
      - run: make test"
insert() { edit "      - run: make test" "$1
      - run: make test"; }
T() { t "$1" "$2" "$(insert "$3")"; }

tm() {
  entry "$BASE" "$(edit "      - run: make test" "$CACHE")"
  jq "$3" "$tmp/entry.json" >"$tmp/e2" && mv "$tmp/e2" "$tmp/entry.json"
  run
  verdict "$1" "$2"
}

t "pinned first-party cache step" pass "$(edit "      - run: make test" "$CACHE")"
T "new run step" pass "      - run: make lint"
t "edit inside a block scalar" pass "$(edit "          echo two" "          echo three")"
t "comment change" pass "$(edit "on:" "# trigger
on:")"
t "third-party re-pin" pass "$(edit "      - uses: acme/tool@$A" "      - uses: acme/tool@$B")"
T "quoted pinned uses with a comment" pass "      - uses: \"actions/cache@$A\" # cache"
T "new third-party action" "third-party" "      - uses: evil/x@$A"
t "first-party by first_party_owners" pass "$(insert "      - uses: corp/x@$A")" "corp,other"
T "repo owner is first-party" pass "      - uses: repoowner/other@$A"
t "block scalar may hold a glob and an ampersand" pass "$(edit "          echo two" "          ls *.txt && echo a|b")"
T "quoted scalar may hold an ampersand" pass "      - run: \"make a & b\""
T "bang inside an expression" pass "      - if: \${{ !cancelled() }}"
t "block content that looks like a key" pass "$(edit "          echo two" "          note: hello")"
t "renaming a parent leaves its children alone" pass "$(edit "  build:" "  compile:")"

for s in renamed removed copied changed; do
  entry "$BASE" "$(insert "      - run: x")"
  jq --arg s "$s" '.status = $s' "$tmp/entry.json" >"$tmp/e2" && mv "$tmp/e2" "$tmp/entry.json"
  run
  verdict "status $s fails" status
done

tm "patch missing" "patch" 'del(.patch)'
tm "patch empty" "patch" '.patch = ""'
tm "patch without a hunk header" "hunk" '.patch = "+x"'
tm "patch with a stray line" "unexpected" '.patch += "\nstray"'
tm "patch with a carriage return" "carriage" '.patch += "\r"'
tm "additions total disagrees" "additions" '.additions += 1'
tm "deletions total disagrees" "deletions" '.deletions += 1'
tm "hunk count disagrees" "count" '.patch |= sub("(?<s>@@ -[0-9]+),[0-9]+"; "\(.s),99")'
tm "context disagrees with the base" "base" '.patch |= sub("make test"; "make tezt")'
tm "added line disagrees with the head" "head" '.patch |= sub("\\+      - uses: actions/cache"; "+      - uses: actions/cachx")'
tm "patch with no changes while the files differ" "head" '.patch = "@@ -1,1 +1,1 @@\n name: ci" | .additions = 0 | .deletions = 0'
entry "$BASE" "$(edit "      - run: make test" "$CACHE")"
printf '%s\n' "x$BASE" >"$tmp/base"
run
verdict "wrong merge base fails" base
entry "$BASE" "$(edit "      - run: make test" "$CACHE")"
printf '%s\n' "$BASE" >"$tmp/head"
run
verdict "head differing from the patch fails" head
entry "$BASE" "$(edit "      - run: make test" "$CACHE")"
rm -f "$tmp/base"
run
verdict "modified file without a base fails" base

printf 'name: new\non:\n  push:\n' >"$tmp/head"
jq -n --arg p "$(printf '@@ -0,0 +1,3 @@\n+name: new\n+on:\n+  push:')" '{filename:".github/workflows/n.yml",status:"added",additions:3,deletions:0,patch:$p}' >"$tmp/entry.json"
rm -f "$tmp/base"
run
verdict "new file is checked as all added lines" pass
printf 'name: new\njobs:\n  a:\n    runs-on: x\n' >"$tmp/head"
jq -n --arg p "$(printf '@@ -0,0 +1,4 @@\n+name: new\n+jobs:\n+  a:\n+    runs-on: x')" '{filename:".github/workflows/n.yml",status:"added",additions:4,deletions:0,patch:$p}' >"$tmp/entry.json"
run
verdict "new file with runs-on fails" runs-on
printf 'name: x\non:\n' >"$tmp/head"
printf '%s\n' "name: x" "on:" "  push:" "jobs:" "  a:" >"$tmp/base"
jq -n '{filename:"x",status:"modified",additions:1,deletions:0,patch:"@@ -1,1 +1,2 @@\n name: x\n+on:"}' >"$tmp/entry.json"
run
verdict "a patch that omits changed lines fails" head

T "added secrets reference" secrets "      - run: echo \${{ secrets.X }}"
T "added github.token" token "      - run: echo \${{ github.token }}"
T "added environment" environment "      - run: echo environment"
T "added pull_request_target" pull_request_target "      - run: echo pull_request_target"
T "added workflow_run" workflow_run "      - run: echo workflow_run"
T "added self-hosted" self-hosted "      - run: echo self-hosted"
T "added runs-on" runs-on "      - run: echo runs-on"
T "protected words are case-insensitive" permissions "      - run: echo PERMISSIONS"
t "value change under an unchanged permissions key" permissions "$(edit "  contents: read" "  contents: write")"
t "new line under permissions" permissions "$(edit "  contents: read" "  contents: read
  id-token: write")"
t "deeper line under permissions" permissions "$(edit "  contents: read" "  contents: read
    nested: x")"
t "removed line under permissions" permissions "$(edit "  contents: read" "")"
t "runs-on value change" runs-on "$(edit "    runs-on: ubuntu-latest" "    runs-on: macos-latest")"
t "same-indent sequence under runs-on" runs-on "$(edit "    runs-on: ubuntu-latest" "    runs-on:
    - ubuntu-latest
    - self-hosted")"
BASE="$(edit "    runs-on: ubuntu-latest" "    runs-on:
    - ubuntu-latest")"
t "a sibling item added under a same-indent runs-on" runs-on "$(edit "    - ubuntu-latest" "    - ubuntu-latest
    - extra")"
BASE=$PLAIN_BASE
t "block scalar hiding a permissions line" permissions "$(edit "          echo two" "          echo two
          permissions: write-all")"
t "a line after a block scalar is structural again" permissions "$(edit "          echo two" "          echo two
permissions: write-all")"
BASE="$(edit "  contents: read" "  contents: read
other:
  contents: write")"
t "removing the key that kept a line out of permissions" permissions "$(edit "other:" "")"
BASE=$PLAIN_BASE

BASE=$MATRIX_BASE
t "matrix change when runs-on is an expression" strategy "$(edit "        os: [a]" "        os: [a, b]")"
BASE=$BLOCK_BASE
t "matrix change when runs-on is a block value" strategy "$(edit "        os: [a]" "        os: [a, b]")"
BASE=$LITERAL_BASE
t "matrix change when runs-on is a literal" pass "$(edit "        os: [a]" "        os: [a, b]")"
BASE=$PLAIN_BASE

T "expression split across lines" split "      - run: echo \${{ github.sha"
T "stray expression close" split "      - run: echo }}"
T "expression indexing" expression "      - run: echo \${{ env['A'] }}"
T "secret name built with format" expression "      - run: echo \${{ format('{0}', 'A') }}"
T "expression join" expression "      - run: echo \${{ join(a, b) }}"
T "expression toJSON" expression "      - run: echo \${{ toJSON(github) }}"
T "expression fromJSON" expression "      - run: echo \${{ fromJSON(x) }}"
T "if condition with format" expression "      - if: format('a') == 'b'"
T "toJSON(secrets)" secrets "      - run: echo \${{ toJSON(secrets) }}"
T "non-ascii" ascii "      - run: echo caf$(printf '\303\251')"

T "unpinned tag" uses "      - uses: actions/setup-node@v4"
T "short sha" uses "      - uses: actions/setup-node@abc1234"
T "docker action" uses "      - uses: docker://alpine:3"
T "local action" uses "      - uses: ./.github/actions/x"
T "local reusable workflow" uses "      - uses: ./.github/workflows/other.yml"
T "uses expression" uses "      - uses: \${{ matrix.a }}@$A"
T "uses with dot dot" uses "      - uses: actions/../x@$A"
T "uses block scalar" uses "      - uses: |"
T "uses empty" uses "      - uses:"
T "uses in a flow mapping" uses "      - { uses: actions/cache@$A }"
T "uses as a second key" uses "      - name: x, uses: actions/cache@$A"
T "uses in a run string" uses "      - run: echo uses: x"
T "quoted uses key" uses "      - \"uses\": actions/setup-node@v4"
T "uses with trailing text" uses "      - uses: actions/cache@$A extra"

T "anchor" anchor "      - run: &x make"
T "anchor at the start of a line" anchor "      - &x run: make"
T "alias" alias "      - *x"
T "merge key" merge "      - <<: *x"
T "tag" tag "      - !!str run: make"
T "explicit key" explicit "      - ? run"
T "directive" directive "%TAG ! x"
T "extra document" document "---"
T "unbalanced flow" flow "      - run: [a"
T "unclosed quote" quote "      - run: \"abc"
T "double-quoted hex escape" escape "      - run: \"\\x41\""
T "double-quoted unicode escape" escape "      - run: \"\\u0041\""
t "tab indentation" tab "$(edit "      - run: make test" "	- run: make test")"
T "quoted permissions key with a unicode escape" escape "      - \"permis\\u0073ions\": write"
T "quoted permissions key" permissions "      - \"permissions\": write"
t "an anchor in an unchanged line is refused" anchor "$(edit "      - uses: acme/tool@$A" "      - &a uses: acme/tool@$A")"
t "an alias in a changed line is refused" alias "$(edit "      - run: make test" "      - run: *a")"

exit $fail
