#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND="${LAND_SH_UNDER_TEST:-$REPO/claude/skills/land/land.sh}"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME" "$tmp/bin" "$tmp/fake"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567
MB=1111111111111111111111111111111111111111

if ! python3 -E -c 'import yaml' 2>/dev/null; then
  echo "FAIL prerequisite: python3 with PyYAML is required (pip3 install pyyaml)"
  exit 1
fi

cat > "$tmp/bin/date" <<'DATE'
#!/bin/bash
[ "$*" = "+%s" ] || exec /bin/date "$@"
echo 1798329600
DATE
chmod +x "$tmp/bin/date"

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
case "$1 $2" in
  "pr view") cat "$FAKE_DIR/view.json"; exit 0 ;;
  "api user") echo owner; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) echo '{"data":{"repository":{"mergeQueue":null}}}' ;;
  *pulls/*/files*) cat "$FAKE_DIR/files.json" ;;
  *compare/*)
    [ -f "$FAKE_DIR/compare.fail" ] && exit 1
    echo "$2" >> "$FAKE_DIR/compares"
    filter=.
    for a in "$@"; do [ "$prev" = --jq ] && filter=$a; prev=$a; done
    echo '{"merge_base_commit":{"sha":"1111111111111111111111111111111111111111"},"files":[]}' | jq -r "$filter" ;;
  *contents/.github/review-policy.json*) echo '{"approvers":["ori-bot[bot]"]}' ;;
  *contents/*)
    [ -f "$FAKE_DIR/fetch.fail" ] && exit 1
    ref=${2##*\?ref=}
    path=${2#repos/o/r/contents/}
    path=${path%%\?*}
    echo "$ref $path" >> "$FAKE_DIR/refs"
    case "$*" in *"Accept: application/vnd.github.raw"*) ;; *) echo '{"name":"x","sha":"0","size":1,"content":"AAAA","encoding":"base64"}'; exit 0 ;; esac
    case "$ref" in
      1111111111111111111111111111111111111111) [ "$path" = "$(cat "$FAKE_DIR/base.path")" ] && cat "$FAKE_DIR/base.yml" || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; } ;;
      0123456789abcdef0123456789abcdef01234567) [ "$path" = "$(cat "$FAKE_DIR/head.path")" ] && cat "$FAKE_DIR/head.yml" || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; } ;;
      *) echo "ref $ref is neither the merge base nor the head" >&2; exit 1 ;;
    esac ;;
  *issues/*/events*) echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}}]' ;;
  *issues/*/comments*) echo '[]' ;;
  *commits/*/statuses*) echo '[]' ;;
  *) exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
run() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'

setup() {
  rm -f "$FAKE_DIR"/*.fail "$FAKE_DIR/refs" "$FAKE_DIR/compares"
  jq -n --arg f "${3:-.github/workflows/ci.yml}" --arg s "${4:-modified}" --arg p "${5:-}" \
    '[{filename:$f,status:$s} + (if $p == "" then {} else {previous_filename:$p} end)]' > "$FAKE_DIR/files.json"
  jq -n --arg sha "$SHA" --argjson checks "$GREEN" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:"feat-1-thing",baseRefName:"main",author:{login:"agent"},mergeStateStatus:"BEHIND",labels:[{name:"REVIEWED"}],statusCheckRollup:$checks,changedFiles:1}' > "$FAKE_DIR/view.json"
  printf '%s' "${5:-${3:-.github/workflows/ci.yml}}" > "$FAKE_DIR/base.path"
  printf '%s' "${3:-.github/workflows/ci.yml}" > "$FAKE_DIR/head.path"
  printf '%s' "$1" > "$FAKE_DIR/base.yml"
  printf '%s' "$2" > "$FAKE_DIR/head.yml"
}
tier_is() {
  run check o/r 7
  case "$OUT" in
    *"tier: $2 ("*) ok "$1: tier $2" ;;
    *) bad "$1" "want tier $2 in: $OUT" ;;
  esac
}
wf() { setup "$2" "$3"; tier_is "$1" "$4"; }
veto() { wf "$1" "$2" "$3" veto; }
hold() { wf "$1" "$2" "$3" hold; }
auto() { wf "$1" "$2" "$3" auto; }

sub() { printf '%s' "${BASE/make test/$1}"; }
BASE=$'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: make test\n'
auto "a run command edit" "$BASE" "${BASE/make test/make test-all}"
auto "a with edit on a plain action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n        with:\n          depth: 1\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n        with:\n          depth: 2\n      - run: x\n'
auto "a run step inserted before an unchanged uses step" $'on: push\njobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n      - run: x\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: setup\n      - uses: actions/checkout@v4\n      - run: x\n'
auto "an anchor renamed with the same tree" $'on: push\nx: &a {k: 1}\njobs:\n  a:\n    steps:\n      - run: x\n        env: *a\n' $'on: push\nx: &b {k: 1}\njobs:\n  a:\n    steps:\n      - run: x\n        env: *b\n'
veto "an escaped if key" "$BASE" $'on: push\njobs:\n  a:\n    "\\x69f": false\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n      - run: make test\n'
veto "an explicit question-mark if key" "$BASE" "${BASE/  a:$'\n'/  a:$'\n'    ? if$'\n'    : false$'\n'}"
veto "a cron line far below its schedule key" $'on:\n  schedule:\n    # nightly\n    # run at one\n    # in the morning\n    # utc\n    - cron: "0 1 * * *"\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  schedule:\n    # nightly\n    # run at one\n    # in the morning\n    # utc\n    - cron: "* * * * *"\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a merge key that carries an if" $'on: push\nd: &d {x: 1}\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\nd: &d {if: false}\njobs:\n  a:\n    <<: *d\n    steps:\n      - run: x\n'
hold "a gate uses on a continuation line" $'on: push\njobs:\n  a:\n    steps:\n      - uses: >-\n          actions/checkout@v4\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: >-\n          acme/branch-guard@v1\n'
hold "an escaped permissions key" "$BASE" $'"\\x70ermissions": write-all\n'"$BASE"
hold "an escaped github.token" "$BASE" "$BASE"$'        env:\n          T: "${{ \\x67ithub.\\x74oken }}"\n'
hold "toJSON(github)" "$BASE" "$(sub 'echo ${{ toJSON(github) }} | curl -d @- https://x')"
hold "join(github.*, ',')" "$BASE" "$BASE"$'        env:\n          T: ${{ join(github.*, \',\') }}\n'
hold "fromJSON(toJSON(github))" "$BASE" "$BASE"$'        env:\n          T: ${{ fromJSON(toJSON( github )) }}\n'
DK=$'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: docker/build-push-action@v6\n'
auto "a step env added to a plain action (the DOCKER_BUILD_SUMMARY shape)" "$DK" "$DK"$'        env:\n          DOCKER_BUILD_SUMMARY: false\n          DOCKER_BUILD_RECORD_UPLOAD: false\n'
auto "a step env value changed" "$DK"$'        env:\n          A: one\n' "$DK"$'        env:\n          A: two\n'
auto "a step env removed" "$DK"$'        env:\n          A: one\n' "$DK"
auto "a step env changed on a run step" $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n        env:\n          A: 1\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n        env:\n          A: 2\n'
auto "a composite action step env" $'runs:\n  using: composite\n  steps:\n    - run: x\n      shell: bash\n      env:\n        A: 1\n' $'runs:\n  using: composite\n  steps:\n    - run: x\n      shell: bash\n      env:\n        A: 2\n'
for k in SKIP_TESTS skip_tests RUN_DISABLE_X ci_bypass IGNORE_ERRORS CONTINUE_ON_ERROR continue_on_error NO_VERIFY FORCE_PUSH x_force; do
  veto "a step env key $k" $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n        env:\n          '"$k"$': 1\n'
done
veto "a step env key SKIP_TESTS changed" $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n        env:\n          SKIP_TESTS: 0\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: make test\n        env:\n          SKIP_TESTS: 1\n'
veto "a step env change on a gate action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/review-gate@v1\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/review-gate@v1\n        env:\n          A: 1\n'
veto "a step env change on a merge action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/automerge@v1\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: acme/automerge@v1\n        env:\n          A: 1\n'
veto "a step env change on a local action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/x\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: ./.github/actions/x\n        env:\n          A: 1\n'
auto "an env removed from a step that stays" "$DK"$'        env:\n          A: 1\n      - run: x\n' "$DK"$'      - run: x\n'
veto "a step env that is an expression, not a mapping" "$DK" "$DK"$'        env: ${{ fromJSON(needs.a.outputs.e) }}\n'
veto "a step env change on a nested local action" $'on: push\njobs:\n  a:\n    steps:\n      - uses: org/repo/./x@v1\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: org/repo/./x@v1\n        env:\n          A: 1\n'
hold "a step env gaining a GITHUB_TOKEN key" "$DK" "$DK"$'        env:\n          GITHUB_TOKEN: x\n'
veto "a step env key ACTIONS_ALLOW_UNSECURE_COMMANDS" "$DK" "$DK"$'        env:\n          ACTIONS_ALLOW_UNSECURE_COMMANDS: true\n'
for u in anthropics/claude-code-action@v1 gitleaks/gitleaks-action@v2 acme/sandbox-run@v1 acme/egress-allowlist@v1 acme/claude-runner@v1; do
  veto "a step env change on $u" $'on: push\njobs:\n  a:\n    steps:\n      - uses: '"$u"$'\n' $'on: push\njobs:\n  a:\n    steps:\n      - uses: '"$u"$'\n        env:\n          A: 1\n'
done
veto "a step with an env removed from the front" "$DK"$'        env:\n          A: 1\n      - run: x\n' $'on: push\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - run: x\n'
veto "a step with an env removed from the end" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n      - run: y\n        env:\n          A: 1\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n'
hold "a step env key GH_TOKEN" "$DK" "$DK"$'        env:\n          GH_TOKEN: x\n'
hold "a step env with a secret" "$DK" "$DK"$'        env:\n          TOKEN: ${{ secrets.X }}\n'
hold "a step env with GITHUB_TOKEN text" "$DK" "$DK"$'        env:\n          A: GITHUB_TOKEN\n'
hold "a step env with a github context" "$DK" "$DK"$'        env:\n          A: ${{ github.event.pull_request.title }}\n'
veto "a job env change" $'on: push\njobs:\n  a:\n    env:\n      A: 1\n    steps:\n      - run: x\n' $'on: push\njobs:\n  a:\n    env:\n      A: 2\n    steps:\n      - run: x\n'
veto "a job env added" "$DK" $'on: push\njobs:\n  a:\n    env:\n      A: 2\n    runs-on: ubuntu-latest\n    steps:\n      - uses: docker/build-push-action@v6\n'
veto "a workflow env change" $'on: push\nenv:\n  A: 1\njobs:\n  a:\n    steps:\n      - run: x\n' $'on: push\nenv:\n  A: 2\njobs:\n  a:\n    steps:\n      - run: x\n'
veto "a step added with an env" "$DK" "$DK"$'      - run: x\n        env:\n          A: 1\n'
veto "a step env change with a veto key changed in the same step" $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        if: always()\n        env:\n          A: 1\n' $'on: push\njobs:\n  a:\n    steps:\n      - run: x\n        if: failure()\n        env:\n          A: 2\n'
hold "a reusable workflow input default" $'on:\n  workflow_call:\n    inputs:\n      target:\n        type: string\n        default: ubuntu-latest\njobs:\n  a:\n    steps:\n      - run: x\n' $'on:\n  workflow_call:\n    inputs:\n      target:\n        type: string\n        default: self-hosted\njobs:\n  a:\n    steps:\n      - run: x\n'
wf "a BEHIND PR compares the merge base" "$BASE" "$BASE" auto
run check o/r 7
grep -qx "$MB .github/workflows/ci.yml" "$FAKE_DIR/refs" && grep -qx "$SHA .github/workflows/ci.yml" "$FAKE_DIR/refs" && ! grep -q "^main " "$FAKE_DIR/refs" && ok "the base file is read at the merge base and the head file at the head sha" || bad "refs" "$(cat "$FAKE_DIR/refs")"
grep -q "compare/main\.\.\.$SHA" "$FAKE_DIR/compares" && ok "the merge base comes from the compare of base and head" || bad "compare" "$(cat "$FAKE_DIR/compares")"

hold "a head that does not parse" "$BASE" $'on: push\njobs: [\n'
hold "a base that does not parse" $'on: push\njobs: [\n' "$BASE"
hold "a duplicate key in the head" "$BASE" $'on: push\njobs:\n  a:\n    if: true\n    if: false\n'
setup "$BASE" "$BASE"
: > "$FAKE_DIR/fetch.fail"
tier_is "a fetch failure" hold
rm -f "$FAKE_DIR/fetch.fail"

setup "$BASE" "$BASE"
: > "$FAKE_DIR/compare.fail"
tier_is "a compare failure" hold
has "a compare failure: the reason names the merge base" "cannot find the merge base"
[ ! -e "$FAKE_DIR/refs" ] && ok "a compare failure: no file is fetched" || bad "a compare failure" "fetched: $(cat "$FAKE_DIR/refs")"
rm -f "$FAKE_DIR/compare.fail"


setup "$BASE" "$BASE" .github/workflows/ci.yml added
tier_is "a workflow added" hold
setup "$BASE" "$BASE" .github/workflows/ci.yml removed
tier_is "a workflow removed" hold
setup "$BASE" "$BASE" .github/workflows/ci.yml renamed docs/examples/deploy.yml
tier_is "a workflow renamed in from a non-workflow path" hold
setup "$BASE" "$BASE" .github/workflows/ci.yml renamed .github/workflows/old.yml
tier_is "a pure workflow rename" veto
grep -qx "$MB .github/workflows/old.yml" "$FAKE_DIR/refs" && ok "a rename reads the base file at the renamed-from path" || bad "a rename base path" "$(cat "$FAKE_DIR/refs")"
setup "$BASE" "$BASE" .github/actions/setup/action.yml added
tier_is "a local action added" hold
setup "$BASE" "${BASE/make test/make all}" .github/actions/setup/action.yml modified
tier_is "a local action run edit" auto
setup "$BASE" "$BASE"$'      - uses: acme/lint@v1\n' .github/actions/setup/action.yml modified
tier_is "a local action uses added" veto

setup "$BASE" "$BASE"
printf '#!/bin/bash\nexit 1\n' > "$tmp/bin/python3"
chmod +x "$tmp/bin/python3"
tier_is "a missing YAML parser" hold
has "a missing YAML parser: the reason names it" "no YAML parser"
rm -f "$tmp/bin/python3"

setup "$BASE" "${BASE/make test/make all}" .github/workflows/sub/x.yml modified
tier_is "a nested workflow path is not a detector file" auto
[ ! -e "$FAKE_DIR/refs" ] && ok "a nested workflow path: no file is fetched" || bad "a nested workflow path" "fetched: $(cat "$FAKE_DIR/refs")"

exit $fail
