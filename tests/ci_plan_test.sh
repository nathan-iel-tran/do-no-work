#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
. tests/stub_lib.sh
WF="${WF:-.github/workflows/ci.yml}"
failures=0

ok() {
  if "${@:2}"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}

has() { grep -qE -- "$1" <<< "$2"; }
lacks() { ! has "$@"; }

WORKT="$(mktemp -d)"
trap 'rm -rf "$WORKT"' EXIT

SB="$WORKT/sb"
mkdir -p "$SB/scripts"
cp scripts/ci-plan.sh "$SB/scripts/ci-plan.sh"
printf '%s\n' 'cat > "$STUB_STDIN"' 'if [ -n "${STUB_RC:-}" ]; then exit "$STUB_RC"; fi' 'printf "%s\n" "${STUB_OUT-}"' | stub_install "$SB/scripts" ci-touched-suites.sh

UBUNTU_FOUR='ubuntu-latest 1 4|ubuntu-latest 2 4|ubuntu-latest 3 4|ubuntu-latest 4 4|'
UBUNTU_THREE='ubuntu-latest 1 3|ubuntu-latest 2 3|ubuntu-latest 3 3|'

plan() {
  local event="$1"
  shift
  rm -f "$WORKT/stub-in"
  PLAN_RC=0
  printf '%s\n' "$@" | (cd "$SB" && STUB_STDIN="$WORKT/stub-in" bash scripts/ci-plan.sh "$event") > "$WORKT/out" 2> "$WORKT/err" || PLAN_RC=$?
}
rows_of() {
  grep -o '{"os":"[a-z-]*","part":[0-9]*,"parts":[0-9]*}' "$WORKT/out" | sed 's/{"os":"\([a-z-]*\)","part":\([0-9]*\),"parts":\([0-9]*\)}/\1 \2 \3/' | grep "^$1 " | tr '\n' '|'
}
suites_of() { sed -n 's/^suites=//p' "$WORKT/out"; }
asked_touched() { [ -f "$WORKT/stub-in" ]; }
plan_is() {
  local ubuntu="$UBUNTU_FOUR"
  if [ "$1" = "$MAC_FULL" ]; then ubuntu="$UBUNTU_THREE"; fi
  [ "$PLAN_RC" = 0 ] && [ "$(rows_of ubuntu-latest)" = "$ubuntu" ] && [ "$(rows_of macos-latest)" = "$1" ] && [ "$(suites_of)" = "$2" ]
}
MAC_NONE=''
MAC_FULL='macos-latest 1 2|macos-latest 2 2|'
MAC_ONE='macos-latest 1 1|'

echo "-- pull request, prose only"
for p in docs/x.md docs/a/b.md changelog.d/chore-1.md openspec/changes/c/proposal.md README.md CHANGELOG.md LICENSE; do
  plan pull_request "$p"
  ok "$p alone: no macOS entry, the four Ubuntu parts stay" plan_is "$MAC_NONE" ''
  ok "$p alone: ci-touched-suites is not asked" test "$(asked_touched && echo asked)" = ""
done
plan pull_request docs/x.md changelog.d/chore-1.md README.md
ok "several prose paths: no macOS entry" plan_is "$MAC_NONE" ''
ok "the plan is one matrix object on stdout" has '^matrix=\{"include":\[.*\]\}$' "$(cat "$WORKT/out")"

echo "-- pull request, a CI file changed"
for p in .github/workflows/ci.yml .github/pr-size.conf .github/CODEOWNERS scripts/ci-plan.sh scripts/ci-touched-suites.sh scripts/ci-push-dedupe.sh tests/run-all.sh tests/isolation-suites.sh tests/isolation_lib.sh; do
  plan pull_request "$p"
  ok "$p: two macOS parts, three Ubuntu parts, everything" plan_is "$MAC_FULL" full
  ok "$p: ci-touched-suites is not asked" test "$(asked_touched && echo asked)" = ""
done
plan pull_request docs/x.md tests/run-all.sh
ok "a CI file among prose paths: two macOS parts, three Ubuntu parts, everything" plan_is "$MAC_FULL" full
plan pull_request bin/foo tests/run-all.sh
ok "a CI file among code paths: two macOS parts, three Ubuntu parts, everything" plan_is "$MAC_FULL" full

echo "-- pull request, files only some suites use go to ci-touched-suites"
for p in tests/suite-seconds.txt tests/suite-seconds.Linux.txt tests/test-lib.sh tests/fixtures/a.txt tests/helpers/h.sh .github/workflows/claude-review.yml .github/workflows/pr-size.yml; do
  STUB_OUT='a_test.sh,portability_test.sh' plan pull_request "$p"
  ok "$p: one macOS part running the suites ci-touched-suites printed" plan_is "$MAC_ONE" 'a_test.sh,portability_test.sh'
  ok "$p: ci-touched-suites is asked, with the path" test "$(cat "$WORKT/stub-in" 2>/dev/null)" = "$p"
  STUB_OUT=full plan pull_request "$p"
  ok "$p: ci-touched-suites saying full still gives the full plan" plan_is "$MAC_FULL" full
done
STUB_OUT='a_test.sh,portability_test.sh' plan pull_request .github/workflows/ci.yml tests/test-lib.sh
ok "ci.yml among helpers still gives the full plan, without asking" plan_is "$MAC_FULL" full
ok "ci.yml among helpers: ci-touched-suites is not asked" test "$(asked_touched && echo asked)" = ""

echo "-- pull request, ci-touched-suites decides"
STUB_OUT=full plan pull_request bin/shared
ok "ci-touched-suites says full: two macOS parts, three Ubuntu parts, everything" plan_is "$MAC_FULL" full
ok "ci-touched-suites got the changed paths on stdin" test "$(cat "$WORKT/stub-in")" = "bin/shared"
STUB_OUT='a_test.sh,portability_test.sh' plan pull_request bin/foo docs/x.md
ok "a list: one macOS part running that list, four Ubuntu parts" plan_is "$MAC_ONE" 'a_test.sh,portability_test.sh'
ok "ci-touched-suites got every changed path, prose included" test "$(sort "$WORKT/stub-in" | tr '\n' ' ')" = "bin/foo docs/x.md "
STUB_OUT='b_test.sh,portability_test.sh' plan pull_request tests/b_test.sh
ok "a top-level test file is not a CI file: one macOS part" plan_is "$MAC_ONE" 'b_test.sh,portability_test.sh'
STUB_OUT='b_test.sh,portability_test.sh' plan pull_request tests/isolation_suites_eintr_test.sh
ok "a suite whose name starts with isolation is a suite, not the isolation shards: one macOS part" plan_is "$MAC_ONE" 'b_test.sh,portability_test.sh'
STUB_OUT=full plan pull_request
ok "no changed paths: two macOS parts, three Ubuntu parts, everything, without asking ci-touched-suites" plan_is "$MAC_FULL" full
STUB_RC=3 STUB_OUT=full plan pull_request bin/foo
ok "ci-touched-suites failing fails the plan" test "$PLAN_RC" != 0
ok "a failed plan prints no matrix, so nothing falls back to a wider or narrower one" test ! -s "$WORKT/out"
STUB_OUT='' plan pull_request bin/foo
ok "ci-touched-suites printing nothing fails the plan" test "$PLAN_RC" != 0
ok "that prints no matrix either" test ! -s "$WORKT/out"

echo "-- push"
STUB_OUT=a_test.sh plan push docs/x.md
ok "push: two macOS parts, three Ubuntu parts, everything, whatever paths there are" plan_is "$MAC_FULL" full
ok "push: ci-touched-suites is not asked" test "$(asked_touched && echo asked)" = ""
STUB_OUT=a_test.sh plan push
ok "push with no paths is the same full plan" plan_is "$MAC_FULL" full

echo "-- merge group, the group's whole diff against its base"
tgit() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
MG="$WORKT/mg"
mg_init() {
  rm -rf "$MG"
  mkdir -p "$MG/scripts" "$MG/tests" "$MG/bin" "$MG/docs"
  cp scripts/ci-plan.sh scripts/ci-touched-suites.sh "$MG/scripts/"
  echo smoke > "$MG/tests/portability_test.sh"
  echo 'bash bin/foo' > "$MG/tests/foo_test.sh"
  echo 'bash bin/bar' > "$MG/tests/bar_test.sh"
  echo foo > "$MG/bin/foo"
  echo bar > "$MG/bin/bar"
  echo orphan > "$MG/bin/orphan"
  echo doc > "$MG/docs/a.md"
  (cd "$MG" && tgit init -q && tgit add -A && tgit commit -q -m base)
  MG_BASE="$(git -C "$MG" rev-parse HEAD)"
}
mg_pr() {
  (cd "$MG" && mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" > "$1" && tgit add -A && tgit commit -q -m "pr $1")
}
mg_plan() {
  PLAN_RC=0
  (cd "$MG" && bash scripts/ci-plan.sh merge_group "$@") > "$WORKT/out" 2> "$WORKT/err" || PLAN_RC=$?
}
mg_in_err() { grep -qF -- "$1" "$WORKT/err"; }

mg_init
mg_pr bin/foo 'foo changed'
mg_plan "$MG_BASE"
ok "one pull request: one macOS part running the suite that names its script and the smoke suite" plan_is "$MAC_ONE" 'foo_test.sh,portability_test.sh'

mg_init
mg_pr bin/foo 'foo changed'
mg_pr bin/bar 'bar changed'
mg_pr docs/a.md 'doc changed'
mg_plan "$MG_BASE"
ok "several pull requests: the suites of every one of them" plan_is "$MAC_ONE" 'bar_test.sh,foo_test.sh,portability_test.sh'

mg_init
mg_pr docs/a.md 'doc changed'
mg_pr docs/b.md 'doc'
mg_plan "$MG_BASE"
ok "prose only: no macOS entry, four Ubuntu parts" plan_is "$MAC_NONE" ''

mg_init
mg_pr bin/orphan 'orphan changed'
mg_plan "$MG_BASE"
ok "a path no suite names: everything" plan_is "$MAC_FULL" full

mg_init
mg_pr bin/foo 'foo changed'
mg_pr scripts/ci-extra.sh 'echo extra'
mg_plan "$MG_BASE"
ok "a CI script among scoped paths: everything" plan_is "$MAC_FULL" full
ok "and the reason is the CI file rule, not a failing mapping" mg_in_err "is a CI file"

mg_init
mg_pr bin/foo 'foo changed'
mg_pr .github/workflows/ci.yml 'name: ci'
mg_plan "$MG_BASE"
ok "a workflow among scoped paths: everything" plan_is "$MAC_FULL" full
ok "and the reason is the CI file rule, not a failing mapping" mg_in_err "is a CI file"

mg_init
mg_pr tests/foo_test.sh 'bash bin/foo again'
mg_plan "$MG_BASE"
ok "a changed suite runs itself and the smoke suite" plan_is "$MAC_ONE" 'foo_test.sh,portability_test.sh'

mg_init
(cd "$MG" && tgit mv docs/a.md docs/renamed.md && tgit commit -q -m rename-doc)
mg_plan "$MG_BASE"
ok "a renamed prose file counts as prose under both names: no macOS entry" plan_is "$MAC_NONE" ''

mg_init
(cd "$MG" && tgit mv bin/foo bin/foo-moved && tgit commit -q -m rename-code)
mg_plan "$MG_BASE"
ok "a renamed script is checked under both names, and the new one is named by no suite: everything" plan_is "$MAC_FULL" full

mg_init
(cd "$MG" && tgit rm -q bin/bar && tgit commit -q -m delete)
mg_plan "$MG_BASE"
ok "a deleted script still runs the suite that names it" plan_is "$MAC_ONE" 'bar_test.sh,portability_test.sh'

mg_init
mg_plan "$MG_BASE"
ok "an empty diff: everything" plan_is "$MAC_FULL" full
ok "an empty diff says why on stderr" mg_in_err "empty"

mg_init
mg_pr bin/foo 'foo changed'
mg_plan
ok "no base given: everything" plan_is "$MAC_FULL" full
mg_plan ''
ok "an empty base: everything" plan_is "$MAC_FULL" full
mg_plan 'refs/heads/main'
ok "a base that is not a full sha: everything" plan_is "$MAC_FULL" full
mg_plan 0123456789012345678901234567890123456789
ok "a base that is in no repository and cannot be fetched: everything" plan_is "$MAC_FULL" full
ok "and the reason is the failed fetch" mg_in_err "cannot be fetched"
mg_plan
ok "no base given says no usable base" mg_in_err "no usable base sha"

mg_init
mg_pr bin/foo 'foo changed'
mkdir -p "$WORKT/failing-mg-diff"
printf 'if [ "$1" = diff ]; then exit 1; fi\nexec %s "$@"\n' "$(command -v git)" | stub_install "$WORKT/failing-mg-diff" git
PLAN_RC=0
(cd "$MG" && PATH="$WORKT/failing-mg-diff:$PATH" bash scripts/ci-plan.sh merge_group "$MG_BASE") > "$WORKT/out" 2> "$WORKT/err" || PLAN_RC=$?
ok "a failed diff: everything, and the plan still succeeds" plan_is "$MAC_FULL" full
ok "and the reason is the failed diff, not an empty one" mg_in_err "the diff against the base failed"

mg_init
mg_pr bin/foo 'foo changed'
printf '%s\n' '#!/bin/bash' 'exit 3' > "$MG/scripts/ci-touched-suites.sh"
mg_plan "$MG_BASE"
ok "ci-touched-suites failing: everything, and the plan still succeeds" plan_is "$MAC_FULL" full
ok "and the reason is the failed mapping" mg_in_err "could not be planned"
printf '%s\n' '#!/bin/bash' 'exit 0' > "$MG/scripts/ci-touched-suites.sh"
mg_plan "$MG_BASE"
ok "ci-touched-suites printing nothing: everything" plan_is "$MAC_FULL" full

mg_init
mg_pr bin/foo 'foo changed'
rm -rf "$WORKT/mg-origin" "$WORKT/mg-shallow"
git clone -q --bare "$MG" "$WORKT/mg-origin"
git clone -q --depth=1 "file://$WORKT/mg-origin" "$WORKT/mg-shallow"
MG_FULL="$MG"
MG="$WORKT/mg-shallow"
mg_plan "$MG_BASE"
ok "a shallow checkout without the base fetches it and scopes the group" plan_is "$MAC_ONE" 'foo_test.sh,portability_test.sh'
MG="$MG_FULL"

mg_init
mg_pr bin/foo 'foo changed'
mg_plan "$MG_BASE" extra
ok "an extra argument is ignored" plan_is "$MAC_ONE" 'foo_test.sh,portability_test.sh'

echo "-- arguments"
plan workflow_dispatch docs/x.md
ok "an event the workflow does not list exits 2" test "$PLAN_RC" = 2
(cd "$SB" && bash scripts/ci-plan.sh < /dev/null > /dev/null 2>&1)
ok "no event exits 2" test "$?" = 2

echo "-- the real ci-touched-suites"
REAL_OUT="$WORKT/real"
real_plan() { printf '%s\n' "$2" | scripts/ci-plan.sh "$1" > "$REAL_OUT" 2> /dev/null; }
real_plan pull_request docs/scripts.md
ok "a docs path in this repository plans no macOS part" test "$(grep -c '"os":"macos-latest"' "$REAL_OUT")" = 0
real_plan pull_request tests/ci_plan_test.sh
ok "this suite alone plans one macOS part" test "$(grep -o '"os":"macos-latest"' "$REAL_OUT" | grep -c .)" = 1
ok "and runs this suite and the portability scan" has '^suites=.*ci_plan_test\.sh.*portability_test\.sh' "$(cat "$REAL_OUT")"
real_plan pull_request tests/run-all.sh
ok "the runner plans both macOS parts" test "$(grep -o '"os":"macos-latest"' "$REAL_OUT" | grep -c .)" = 2
for p in tests/run-all.sh tests/isolation-suites.sh tests/isolation_lib.sh .github/workflows/ci.yml scripts/ci-plan.sh scripts/ci-touched-suites.sh; do
  real_plan pull_request "$p"
  ok "the real $p plans both macOS parts" test "$(grep -o '"os":"macos-latest"' "$REAL_OUT" | grep -c .)" = 2
done
for p in tests/suite-seconds.txt tests/suite-seconds.Linux.txt .github/workflows/pr-size.yml; do
  real_plan pull_request "$p"
  ok "the real $p plans one macOS part, not a full set" test "$(grep -o '"os":"macos-latest"' "$REAL_OUT" | grep -c .)" = 1
done

echo "-- the plan job"
job() { awk -v head="  $1:" '$0 == head { on = 1; next } on && /^  [a-z][a-z-]*:/ { exit } on' "$WF"; }
setting() { job "$2" | sed -n "s/^    $1: //p" | head -1; }
PLAN_JOB="$(job plan)"
SHARD_JOB="$(job shard)"
ok "ci.yml has a plan job" test -n "$PLAN_JOB"
ok "plan runs on a hosted Ubuntu runner" has '^    runs-on: ubuntu-latest$' "$PLAN_JOB"
ok "plan never names the self-hosted label" lacks 'self-hosted' "$PLAN_JOB"
ok "plan needs dedupe and is skipped with it" test "$(setting needs plan)|$(setting if plan)" = "dedupe|\${{ !cancelled() && needs.dedupe.outputs.skip != 'true' }}"
ok "plan has a time limit" has '^    timeout-minutes: [0-9]+$' "$PLAN_JOB"
ok "plan checks out two commits, so the first parent of the merge commit is there" has 'fetch-depth: 2' "$PLAN_JOB"
ok "plan outputs the matrix from its step" has '^      matrix: \$\{\{ steps\.plan\.outputs\.matrix \}\}$' "$PLAN_JOB"
ok "plan outputs the suites from its step" has '^      suites: \$\{\{ steps\.plan\.outputs\.suites \}\}$' "$PLAN_JOB"
ok "the step has the id plan" has '^        id: plan$' "$PLAN_JOB"

echo "-- the shard job takes the plan"
ok "shard needs dedupe and plan" test "$(setting needs shard)" = "[dedupe, plan]"
ok "shard runs only when plan succeeded, so a failed plan fails both required checks" has "needs\\.plan\\.result == 'success'" "$(setting if shard)"
ok "shard still skips with dedupe" has "needs\\.dedupe\\.outputs\\.skip != 'true'" "$(setting if shard)"
ok "the matrix comes from the plan" has '^        include: \$\{\{ fromJSON\(needs\.plan\.outputs\.matrix\)\.include \}\}$|^      matrix: \$\{\{ fromJSON\(needs\.plan\.outputs\.matrix\) \}\}$' "$SHARD_JOB"
ok "the shard job lists no matrix row of its own" lacks '^ *- \{ os:' "$SHARD_JOB"
ok "the Tests step reads the suites from the plan" has 'SUITES: \$\{\{ needs\.plan\.outputs\.suites \}\}' "$SHARD_JOB"
ok "the shard job no longer picks suites in a step" lacks 'steps\.scope|ci-touched-suites|id: scope' "$SHARD_JOB"
ok "the shard job name carries os, part and parts" has '^    name: shard \(\$\{\{ matrix\.os \}\} \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}\)$' "$SHARD_JOB"

echo "-- the plan step against a real merge commit"
run_block() { awk '/^        run: \|$/ { on = 1; next } on && /^          / { sub(/^          /, ""); print; next } on { exit }' <<< "$1"; }
PLAN_RUN="$(run_block "$PLAN_JOB")"
STUB_PLAN='printf "%s\n" "$*" > "$STUB_ARGS"
cat > "$STUB_STDIN"
if [ -n "${STUB_RC:-}" ]; then exit "$STUB_RC"; fi
printf "matrix=M\nsuites=S\n"'
build_pr_repo() {
  rm -rf "$WORKT/pr"
  mkdir -p "$WORKT/pr/scripts"
  (
    cd "$WORKT/pr" || exit 1
    tgit init -q
    tgit symbolic-ref HEAD refs/heads/main
    printf '%s\n' "$STUB_PLAN" | stub_install scripts ci-plan.sh
    echo base > old.txt
    tgit add -A
    tgit commit -q -m base
    tgit checkout -q -b feature
    echo f1 > f1.txt
    tgit mv old.txt new.txt
    tgit add -A
    tgit commit -q -m feature
    tgit checkout -q main
    echo m1 > m1.txt
    tgit add -A
    tgit commit -q -m main-moved
    tgit merge -q --no-ff -m merge feature
  )
}
run_plan_step() {
  : > "$WORKT/gh-out"
  : > "$WORKT/step-args"
  : > "$WORKT/step-in"
  STEP_RC=0
  (cd "$WORKT/pr" && PATH="${STEP_BIN:+$STEP_BIN:}$PATH" EVENT="$1" BASE_SHA="${STEP_BASE-}" GITHUB_OUTPUT="$WORKT/gh-out" STUB_ARGS="$WORKT/step-args" STUB_STDIN="$WORKT/step-in" bash -e -c "$PLAN_RUN" > /dev/null 2>&1) || STEP_RC=$?
}
failed_empty() { [ "$STEP_RC" -ne 0 ] && [ ! -s "$WORKT/gh-out" ]; }
ok "the plan step has a script to run" test -n "$PLAN_RUN"
ok "no expression sits inside the script text of the plan step" lacks '\$\{\{' "$PLAN_RUN"
ok "the plan step reads the event from an environment variable" has 'EVENT: \$\{\{ github\.event_name \}\}' "$PLAN_JOB"
build_pr_repo
run_plan_step pull_request
ok "on a merge commit the step writes the matrix and suites to the step output" test "$STEP_RC:$(cat "$WORKT/gh-out")" = "0:matrix=M
suites=S"
ok "it runs ci-plan.sh for the pull_request event" test "$(cat "$WORKT/step-args")" = pull_request
ok "it gives ci-plan.sh the pull request's own changes, a rename as both paths, and not what main did meanwhile" test "$(tr '\n' ' ' < "$WORKT/step-in")" = "f1.txt new.txt old.txt "
STUB_RC=3 run_plan_step pull_request
ok "when ci-plan.sh fails the step fails and writes no output" failed_empty
mkdir -p "$WORKT/failing-diff"
printf 'if [ "$1" = diff ]; then exit 1; fi\nexec %s "$@"\n' "$(command -v git)" | stub_install "$WORKT/failing-diff" git
STEP_BIN="$WORKT/failing-diff" run_plan_step pull_request
ok "when the diff fails the step fails and writes no output" failed_empty
run_plan_step push
ok "on a push the step writes the output from the same merge commit" test "$STEP_RC:$(cat "$WORKT/gh-out")" = "0:matrix=M
suites=S"
ok "on a push ci-plan.sh gets the push event" test "$(cat "$WORKT/step-args")" = push
(cd "$WORKT/pr" && tgit checkout -q --detach feature)
run_plan_step pull_request
ok "on a pull request checkout that is not a merge commit the step fails and writes no output" failed_empty
run_plan_step merge_group
ok "on a merge group a plain commit is fine, and with no base sha ci-plan.sh gets none" test "$STEP_RC:$(cat "$WORKT/step-args")" = "0:merge_group"
STEP_BASE=0123456789abcdef0123456789abcdef01234567 run_plan_step merge_group
ok "on a merge group the step hands ci-plan.sh the group's base sha" test "$STEP_RC:$(cat "$WORKT/step-args")" = "0:merge_group 0123456789abcdef0123456789abcdef01234567"
ok "the plan step reads the base sha from the merge group payload through an environment variable" has 'BASE_SHA: \$\{\{ github\.event\.merge_group\.base_sha \}\}' "$PLAN_JOB"

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all ci plan checks passed"
