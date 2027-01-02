#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="${WORKFLOW_DIFF_UNDER_TEST:-$REPO/claude/skills/land/workflow_diff.py}"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! python3 -E "$HELPER" --check 2>/dev/null; then
  echo "FAIL prerequisite: python3 with PyYAML is required (pip3 install pyyaml)"
  exit 1
fi

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }

diff_tier() {
  printf '%s' "$1" > "$tmp/base.yml"
  printf '%s' "$2" > "$tmp/head.yml"
  OUT="$(python3 -E "$HELPER" "$tmp/base.yml" "$tmp/head.yml" ${NAME:+"$NAME"} 2>/dev/null)" || { echo error; return; }
  case "$OUT" in
    "") echo auto ;;
    hold*) echo hold ;;
    *) echo veto ;;
  esac
}
wf() {
  local got
  got=$(diff_tier "$2" "$3")
  [ "$got" = "$4" ] && ok "$1: $4" || bad "$1" "want $4, got $got"
}
veto() { wf "$1" "$2" "$3" veto; }
hold() { wf "$1" "$2" "$3" hold; }
auto() { wf "$1" "$2" "$3" auto; }
error() { wf "$1" "$2" "$3" error; }
sub() { printf '%s' "${BASE/make test/$1}"; }
BASE=$'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: make test\n'

auto "a run command edit" "$BASE" "${BASE/make test/make test-all}"
auto "a comment-only edit" "$BASE" "${BASE}# note"$'\n'
auto "a with edit on a plain action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n        with:\n          depth: 1\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n        with:\n          depth: 2\n      - run: x\n'
auto "a run step inserted before an unchanged uses step" $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: setup\n      - uses: actions/checkout@v4\n      - run: x\n'
auto "a run block scalar edited" $'on: push\njobs:\n  a:\n    steps:\n      - run: |\n          echo one\n          echo two\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: |\n          echo one\n          echo three\n'
auto "a requoted key and value that parse the same" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n' $'"on": push\njobs:\n  "a":\n    steps:\n      - "run": "x"\n'
auto "an unchanged permissions block beside a run edit" $'on: push\npermissions:\n  contents: read\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\npermissions:\n  contents: read\njobs:\n  a:\n    steps:\n      - run: y\n'
auto "an anchor renamed with the same tree" $'on: push\nx: &a {k: 1}\njobs:\n  a:\n    steps:\n      - run: x\n        env: *a\n' $'on: push\nx: &b {k: 1}\njobs:\n  a:\n    steps:\n      - run: x\n        env: *b\n'

veto "if added" "$BASE" $'on: push\njobs:\n  a:\n    if: github.ref == \'refs/heads/main\'\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: make test\n'
veto "if removed" $'on: push\njobs:\n  a:\n    steps:\n      - if: always()\n        run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "an escaped if key" "$BASE" $'on: push\njobs:\n  a:\n    "\\x69f": false\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: make test\n'
veto "a unicode-escaped if key" "$BASE" "${BASE/  a:$'\n'/  a:$'\n'    \"\\u0069f\": false$'\n'}"
veto "an explicit question-mark if key" "$BASE" "${BASE/  a:$'\n'/  a:$'\n'    ? if$'\n'    : false$'\n'}"
veto "a flow-mapping if key" $'on: push\njobs:\n  a: {steps: [{run: x}]}\n' $'on: push\njobs:\n  a: {"\\x69f": false, steps: [{run: x}]}\n'
veto "if folded over lines" $'on: push\njobs:\n  a:\n    if: >-\n      github.ref == \'refs/heads/main\' &&\n      github.event_name == \'push\'\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    if: >-\n      github.ref == \'refs/heads/main\' &&\n      true\n    steps:\n      - run: x\n'
veto "continue-on-error added" "$BASE" "${BASE/runs-on: ubuntu-latest/runs-on: ubuntu-latest$'\n'    continue-on-error: true}"
veto "continue-on-error written as yes" "$BASE" "${BASE/runs-on: ubuntu-latest/runs-on: ubuntu-latest$'\n'    continue-on-error: yes}"
veto "runs-on changed" "$BASE" "${BASE/ubuntu-latest/self-hosted}"
veto "needs removed" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n  b:\n    needs: [a]\n    steps:\n      - run: y\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n  b:\n    steps:\n      - run: y\n'
veto "environment removed" $'on: push\njobs:\n  a:\n    environment: production\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "environment child edited" $'on: push\njobs:\n  a:\n    environment:\n      name: production\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    environment:\n      name: staging\n    steps:\n      - run: x\n'
veto "a job removed" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n  lint:\n    steps:\n      - run: y\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a job renamed" $'on: push\njobs:\n  a:\n    name: build\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    name: renamed\n    steps:\n      - run: x\n'
veto "the on key swapped" $'on: pull_request\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: [push]\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a trigger added under on" $'on:\n  push:\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n  workflow_dispatch:\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a trigger removed from a list" $'on:\n  - push\n  - pull_request\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  - push\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a trigger removed from a flow sequence" $'on: [push,\n  pull_request,\n  schedule]\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: [push,\n  schedule]\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a cron line far below its schedule key" $'on:\n  schedule:\n    \x23 nightly\n    \x23 run at one\n    \x23 in the morning\n    \x23 utc\n    - cron: "0 1 * * *"\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  schedule:\n    \x23 nightly\n    \x23 run at one\n    \x23 in the morning\n    \x23 utc\n    - cron: "* * * * *"\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a paths entry added" $'on:\n  push:\n    paths-ignore:\n      - docs/**\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n    paths-ignore:\n      - docs/**\n      - claude/**\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a branches entry removed" $'on:\n  push:\n    branches:\n      - main\n      - dev\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n    branches:\n      - main\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a multi-line flow paths list entry added" $'on:\n  push:\n    paths: [\n      "a",\n    ]\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n    paths: [\n      "a",\n      "b",\n    ]\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a types entry added" $'on:\n  pull_request:\n    types: [opened]\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  pull_request:\n    types: [opened, labeled]\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "an action version bump" "$BASE" "${BASE/checkout@v4/checkout@v5}"
veto "a new uses step" "$BASE" "$BASE"$'      - uses: acme/lint@v1\n'
error "a merge key that carries an if" $'on: push\nd: &d {x: 1}\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\nd: &d {if: false}\njobs:\n  a:\n    <<: *d\n    steps:\n      - run: x\n'
veto "an aliased if value" $'on: push\nc: &c always()\njobs:\n  a:\n    if: always()\n    steps:\n      - run: x\n' $'on: push\nc: &c never()\njobs:\n  a:\n    if: *c\n    steps:\n      - run: x\n'
veto "a gate name in a run line" "$BASE" "${BASE/make test/gh pr edit --add-label REVIEWED}"
veto "a needs-human mention" "$BASE" "${BASE/make test/echo needs-human}"
hold "a claude-review tools-ref swap" $'on: push\njobs:\n  review:\n    uses: o/d/.github/workflows/claude-review.yml@aaa\n    with:\n      tools-ref: aaa\n' $'on: push\njobs:\n  review:\n    uses: o/d/.github/workflows/claude-review.yml@aaa\n    with:\n      tools-ref: bbb\n'
veto "a ref swap beside a review caller" $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/x.yml@aaa\n    with:\n      ref: aaa\n      note: claude-review\n' $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/x.yml@aaa\n    with:\n      ref: bbb\n      note: claude-review\n'

hold "a gate uses swapped for a no-op" $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/review-gate\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/noop\n'
hold "a gate uses on a continuation line" $'on: push\njobs:\n  a:\n    steps:\n      - uses: >-\n          actions/checkout@v4\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: >-\n          acme/branch-guard@v1\n'
hold "a reusable review workflow repinned" $'on: push\njobs:\n  a:\n    uses: acme/gates/.github/workflows/golden-review.yml@aaa\n' $'on: push\njobs:\n  a:\n    uses: acme/gates/.github/workflows/golden-review.yml@bbb\n'
hold "a merge action removed" $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/auto-merge@v1\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a local action added" "$BASE" "$BASE"$'      - uses: ./.github/actions/anything\n'
hold "permissions added" "$BASE" $'permissions: write-all\n'"$BASE"
hold "permissions read to write" $'on: push\npermissions:\n  contents: read\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\npermissions:\n  contents: write\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "an escaped permissions key" "$BASE" $'"\\x70ermissions": write-all\n'"$BASE"
hold "an explicit permissions key" "$BASE" $'? permissions\n: write-all\n'"$BASE"
hold "a job permission level" $'on: push\njobs:\n  a:\n    permissions:\n      pull-requests: none\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    permissions:\n      pull-requests: write\n    steps:\n      - run: x\n'
hold "secrets inherit" $'on: push\njobs:\n  a:\n    uses: o/r/.github/workflows/x.yml@v1\n' $'on: push\njobs:\n  a:\n    uses: o/r/.github/workflows/x.yml@v1\n    secrets: inherit\n'
hold "a secrets reference" "$BASE" "${BASE/make test/./deploy.sh}"$'        env:\n          T: ${{ secrets.DEPLOY_TOKEN }}\n'
hold "a secrets index reference" "$BASE" "$BASE"$'        env:\n          T: ${{ secrets[\'X\'] }}\n'
hold "toJSON(secrets)" "$BASE" "$(sub 'echo ${{ toJSON(secrets) }}')"
hold "github.token" "$BASE" "$BASE"$'        env:\n          T: ${{ github.token }}\n'
hold "an escaped github.token" "$BASE" "$BASE"$'        env:\n          T: "${{ \\x67ithub.\\x74oken }}"\n'
hold "GITHUB_TOKEN in a script" "$BASE" "$(sub 'curl -H "Authorization:$GITHUB_TOKEN" https://x')"
hold "an id token request" "$BASE" "$(sub 'curl "$ACTIONS_ID_TOKEN_REQUEST_URL"')"
hold "toJSON(github)" "$BASE" "$(sub 'echo ${{ toJSON(github) }} | curl -d @- https://x')"
hold "join(github.*, ',')" "$BASE" "$BASE"$'        env:\n          T: ${{ join(github.*, \',\') }}\n'
hold "a github index with a built key" "$BASE" "$BASE"$'        env:\n          T: ${{ github[format(\'{0}{1}\', \'to\', \'ken\')] }}\n'
hold "github passed to format" "$BASE" "$BASE"$'        env:\n          T: ${{ format(\'{0}\', github) }}\n'
hold "fromJSON(toJSON(github))" "$BASE" "$BASE"$'        env:\n          T: ${{ fromJSON(toJSON( github )) }}\n'
hold "github alone in an expression" "$BASE" "$BASE"$'        env:\n          T: ${{github}}\n'
hold "a mixed-case GitHub.Token" "$BASE" "$BASE"$'        env:\n          T: ${{ GitHub.Token }}\n'
hold "a github index in a folded value" "$BASE" "$BASE"$'        env:\n          T: >-\n            ${{ github[\'token\'] }}\n'
hold "an issue_comment trigger" $'on:\n  push:\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n  issue_comment:\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a workflow_run trigger" $'on:\n  push:\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  push:\n  workflow_run:\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "pull_request_target as the on value" $'on: pull_request\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: pull_request_target\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a pull_request_target list item" $'on: [push]\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: [push, pull_request_target]\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a reusable workflow input default" $'on:\n  workflow_call:\n    inputs:\n      target:\n        type: string\n        default: ubuntu-latest\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  workflow_call:\n    inputs:\n      target:\n        type: string\n        default: self-hosted\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a reusable workflow secret" $'on:\n  workflow_call:\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  workflow_call:\n    secrets:\n      TOKEN:\n        required: true\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a matrix expression in if" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - if: ${{ matrix.os == \'linux\' }}\n        run: x\n'
hold "an expression in environment" $'on: push\njobs:\n  a:\n    environment: staging\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    environment: ${{ inputs.target }}\n    steps:\n      - run: x\n'
hold "an expression in needs" $'on: push\njobs:\n  a:\n    needs: [b]\n    steps:\n      - run: x\n  b:\n    steps:\n      - run: y\n' $'on: push\njobs:\n  a:\n    needs: ${{ fromJSON(needs.b.outputs.x) }}\n    steps:\n      - run: x\n  b:\n    steps:\n      - run: y\n'
hold "veto and hold changes in one file" "$BASE" $'permissions: write-all\n'"${BASE/make test/make test}"$'      - if: false\n        run: y\n'

error "a head that does not parse" "$BASE" $'on: push\njobs: [\n'
error "a base that does not parse" $'on: push\njobs: [\n' "$BASE"
error "a duplicate key" "$BASE" $'on: push\njobs:\n  a:\n    if: true\n    if: false\n    steps:\n      - run: x\n'
error "a head that is not a mapping" "$BASE" $'- a\n- b\n'
error "an empty head" "$BASE" ""
error "a tab-indented head" "$BASE" $'on: push\njobs:\n\ta: 1\n'
error "an unknown tag in the head" "$BASE" $'on: push\njobs: !!python/object/apply:os.system [x]\n'
veto "a step env edit" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        env:\n          A: 1\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        env:\n          A: 2\n'
veto "a job env key added" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    env:\n      A: 1\n    steps:\n      - run: x\n'
veto "a workflow env edit" $'on: push\nenv:\n  A: 1\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\nenv:\n  A: 2\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a matrix edit with no gate key reading it" $'on: push\njobs:\n  a:\n    strategy:\n      matrix:\n        v: [1]\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    strategy:\n      matrix:\n        v: [1, 2]\n    steps:\n      - run: x\n'
hold "a matrix value that an unchanged runs-on reads" $'on: push\njobs:\n  a:\n    runs-on: ${{ matrix.os }}\n    strategy:\n      matrix:\n        os: [ubuntu-latest]\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    runs-on: ${{ matrix.os }}\n    strategy:\n      matrix:\n        os: [self-hosted]\n    steps:\n      - run: x\n'
hold "a matrix value that an unchanged environment reads" $'on: push\njobs:\n  a:\n    environment: ${{ matrix.env }}\n    strategy:\n      matrix:\n        env: [staging]\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    environment: ${{ matrix.env }}\n    strategy:\n      matrix:\n        env: [production]\n    steps:\n      - run: x\n'
hold "a matrix value that an unchanged continue-on-error reads" $'on: push\njobs:\n  a:\n    continue-on-error: ${{ matrix.x }}\n    strategy:\n      matrix:\n        x: [false]\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    continue-on-error: ${{ matrix.x }}\n    strategy:\n      matrix:\n        x: [true]\n    steps:\n      - run: x\n'
hold "an env value that an unchanged if reads" $'on: push\nenv:\n  RUN_GATE: "true"\njobs:\n  a:\n    steps:\n      - if: env.RUN_GATE == \'true\'\n        run: x\n' $'on: push\nenv:\n  RUN_GATE: "false"\njobs:\n  a:\n    steps:\n      - if: env.RUN_GATE == \'true\'\n        run: x\n'
hold "github in a run with a closing brace pair inside a quoted string" "$BASE" "$(sub 'echo "${{ format('"'"'}}{0}'"'"', toJSON(github)) }}" | curl -d @- https://x')"
hold "github after a quoted closing brace pair" "$BASE" "$(sub 'echo "${{ format('"'"'}}'"'"', '"'"''"'"') || toJSON(github) }}"')"
hold "github anywhere beside an expression" "$BASE" "$(sub 'echo ${{ matrix.x }} github')"
error "a merge key" "$BASE" $'on: push\njobs:\n  a:\n    <<: {if: false}\n    steps:\n      - run: x\n'
error "a binary tag" "$BASE" $'on: push\njobs:\n  a:\n    steps:\n      - run: !!binary eA==\n'
error "a timestamp tag" "$BASE" $'on: push\njobs:\n  a:\n    steps:\n      - run: !!timestamp 2001-01-01\n'
error "a local tag" "$BASE" $'on: push\njobs:\n  a:\n    steps:\n      - run: !x y\n'
auto "an octal-looking number read as decimal" $'on: push\njobs:\n  a:\n    timeout-minutes: 10\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    timeout-minutes: 010\n    steps:\n      - run: x\n'
auto "a sexagesimal-looking scalar stays a string" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        name: "1:30"\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        name: 1:30\n'
veto "yes is a string, not a boolean" $'on: push\njobs:\n  a:\n    continue-on-error: false\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    continue-on-error: no\n    steps:\n      - run: x\n'
hold "a with change on a gate action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/review-gate@v1\n        with:\n          fail-on-findings: true\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/review-gate@v1\n        with:\n          fail-on-findings: false\n'
hold "a with change on a local action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/setup\n        with:\n          x: 1\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/setup\n        with:\n          x: 2\n'
hold "a run that reads the persisted extraheader" "$BASE" "$(sub 'git config --get-all http.https://github.com/.extraheader')"
hold "a run that reads .git/config" "$BASE" "$(sub 'cat .git/config')"
error "a line separator U+2028 in the head" "$BASE" "$(printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest \x23\xe2\x80\xa8    if: x\n    steps:\n      - run: x\n')"
error "a paragraph separator U+2029 in the head" "$BASE" "$(printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest \x23\xe2\x80\xa9    if: x\n    steps:\n      - run: x\n')"
error "a next line U+0085 in the head" "$BASE" "$(printf 'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest \x23\xc2\x85    if: x\n    steps:\n      - run: x\n')"
GS=$'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/github-script@v7\n        with:\n          script: return 1\n'
auto "a script edit in a workflow with no review in its name or content" "$GS" "${GS/return 1/return 2}"
NAME=.github/workflows/review.yml veto "a script edit in a workflow named review" "$GS" "${GS/return 1/return 2}"
auto "a nested unchanged tree" "$BASE" "$BASE"

bump() {
  local want=$1 label=$2 rc=0
  printf '%s' "$3" > "$tmp/base.yml"
  printf '%s' "$4" > "$tmp/head.yml"
  python3 -E "$HELPER" --bump "$tmp/base.yml" "$tmp/head.yml" >/dev/null 2>&1 || rc=$?
  case "$want:$rc" in
    yes:0 | no:1 | err:2) ok "bump $label: $want" ;;
    *) bad "bump $label" "want $want, exit $rc" ;;
  esac
}
step() { printf 'on: push\njobs:\n  a:\n    steps:\n      - uses: %s\n%s      - run: x\n' "$1" "${2:-}"; }
B2=$(step acme/x@v2)
bump yes "a version bump" "$(step taiki-e/install-action@2.91.11)" "$(step taiki-e/install-action@2.91.12)"
bump yes "a sha pin bump" "$(step actions/checkout@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)" "$(step actions/checkout@bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)"
bump yes "a path action bump" "$(step acme/tools/setup@v1.2.3)" "$(step acme/tools/setup@v1.2.4)"
bump yes "a bump beside an unchanged with" "$(step acme/x@v1 $'        with:\n          a: 1\n')" "$(step acme/x@v2 $'        with:\n          a: 1\n')"
bump yes "two bumps in one file" "$(step acme/x@v1)"$'\n      - uses: acme/y@v1\n' "$(step acme/x@v2)"$'\n      - uses: acme/y@v3\n'
bump yes "a comment-only edit" "$(step acme/x@v1)" "$(step acme/x@v1)"$'\n# note\n'
bump no "an action name change" "$(step acme/x@v1)" "$(step evil/x@v2)"
bump no "an action path change" "$(step acme/x/a@v1)" "$(step acme/x/b@v1)"
bump no "a new uses step" "$(step acme/x@v1)" "$(step acme/x@v1)"$'\n      - uses: acme/y@v1\n'
bump no "a removed uses step" "$(step acme/x@v1)"$'\n      - uses: acme/y@v1\n' "$(step acme/x@v1)"
bump no "a with change beside the bump" "$(step acme/x@v1 $'        with:\n          a: 1\n')" "$(step acme/x@v2 $'        with:\n          a: 2\n')"
bump no "a with key added beside the bump" "$(step acme/x@v1)" "$(step acme/x@v2 $'        with:\n          a: 2\n')"
bump no "an extra step beside the bump" "$(step acme/x@v1)" "$B2"$'\n      - run: y\n'
bump no "a run edit beside the bump" "$(step acme/x@v1)" "${B2/run: x/run: y}"
bump no "a local action" "$(step ./.github/actions/setup@v1)" "$(step ./.github/actions/setup@v2)"
bump no "a docker image" "$(step docker://alpine@sha256:aaa)" "$(step docker://alpine@sha256:bbb)"
bump no "a gate action" "$(step acme/review-gate@v1)" "$(step acme/review-gate@v2)"
bump no "a merge action" "$(step acme/automerge@v1)" "$(step acme/automerge@v2)"
bump no "a guard action" "$(step acme/push-guard@v1)" "$(step acme/push-guard@v2)"
bump no "a claude-review reusable workflow" $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/claude-review.yml@aaa\n' $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/claude-review.yml@bbb\n'
bump no "a job-level reusable workflow" $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/build.yml@aaa\n' $'on: push\njobs:\n  r:\n    uses: o/d/.github/workflows/build.yml@bbb\n'
bump no "a ref dropped" "$(step acme/x@v1)" "$(step acme/x)"
bump no "a ref with an expression" "$(step acme/x@v1)" "$(step 'acme/x@${{ github.sha }}')"
bump no "a trigger change beside the bump" "$(step acme/x@v1)" "${B2/on: push/on: pull_request_target}"
bump no "a permissions change beside the bump" "$(step acme/x@v1)" "permissions: write-all"$'\n'"$(step acme/x@v2)"
bump no "a dot segment in the name" "$(step acme/./x@v1)" "$(step acme/./x@v2)"
bump no "a parent segment in the name" "$(step acme/x/../y@v1)" "$(step acme/x/../y@v2)"
bump no "a uses that is not a string" "$(step 5)" "$(step 6)"
bump err "a merge key" "$(step acme/x@v1)" $'on: push\nd: &d {if: false}\njobs:\n  a:\n    <<: *d\n    steps:\n      - uses: acme/x@v2\n'

exit $fail
