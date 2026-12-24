#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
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
before() { [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]; }

job() { awk -v head="  $1:" '$0 == head { on = 1; next } on && /^  [a-z][a-z-]*:/ { exit } on' "$WF"; }
steps_of() { job test | awk '/^      - / { if (n) printf "%s\036", cur; cur = ""; n = 1 } n { cur = cur $0 "\n" } END { if (n) printf "%s\036", cur }'; }
step_with() { steps_of | awk -v RS='\036' -v pat="$1" 'index($0, pat) { printf "%s", $0; exit }'; }
step_index() { steps_of | awk -v RS='\036' -v pat="$1" 'index($0, pat) { print NR; exit }'; }
setting() { job test | sed -n "s/^    $1: //p" | head -1; }
expr_of() { sed -n 's/^.*[$]{{ \(.*\) }}.*$/\1/p' <<< "$1" | head -1; }

EXPRESSION_INTERPRETER_PY='
import json, sys

class Null:
    def __getattr__(self, k): return NULL
    def __bool__(self): return False
    def __eq__(self, o): return o is NULL or o is None
    def __ne__(self, o): return not self.__eq__(o)
    def __hash__(self): return 0

NULL = Null()

class Ctx:
    def __init__(self, d): self._d = d
    def __getattr__(self, k):
        v = self._d.get(k)
        if v is None: return NULL
        return Ctx(v) if isinstance(v, dict) else v

contexts = json.loads(sys.argv[2])
cancelled = bool(contexts.pop("__cancelled", False))
env = {k: Ctx(v) for k, v in contexts.items()}
env["fromJSON"] = json.loads
env["cancelled"] = lambda: cancelled
env["__builtins__"] = {}
try:
    out = eval(sys.argv[1].replace("!cancelled()", "(not cancelled())").replace("&&", " and ").replace("||", " or "), env)
except Exception as e:
    print("ERROR %s: %s" % (type(e).__name__, e)); sys.exit(0)
if out is NULL: out = ""
print(",".join(out) if isinstance(out, list) else out)
'
evaluate() { python3 -I -c "$EXPRESSION_INTERPRETER_PY" "$1" "$2"; }

MINI='self-hosted,macOS,ARM64,mini'
RUNS_ON="$(expr_of "$(setting runs-on)")"
JOBS_EXPR="$(expr_of "$(step_with 'name: Tests' | sed -n 's/^ *JOBS: /JOBS: /p')")"

runs_on() {
  local os="$1" event="$2" head="$3" author="${4:-User}" repo user pr
  case "$head" in
    none) pr='{}' ;;
    *)
      case "$head" in null) repo=null ;; *) repo="{\"full_name\":\"$head\"}" ;; esac
      case "$author" in
        none) user=null ;;
        *:*) user="{\"type\":\"${author%%:*}\",\"login\":\"${author#*:}\"}" ;;
        *) user="{\"type\":\"$author\",\"login\":\"someone\"}" ;;
      esac
      pr="{\"pull_request\":{\"head\":{\"repo\":$repo},\"user\":$user}}"
      ;;
  esac
  evaluate "$RUNS_ON" "{\"github\":{\"event_name\":\"$event\",\"repository\":\"o/r\",\"event\":$pr},\"matrix\":{\"os\":\"$os\"}}"
}

jobs_value() {
  evaluate "$JOBS_EXPR" "{\"matrix\":{\"os\":\"$1\"},\"runner\":{\"environment\":\"$2\"}}"
}

echo "-- check names"
NAME="$(setting name)"
names=""
for os in $(job test | sed -n 's/^        os: \[\(.*\)\]$/\1/p' | tr -d ','); do
  names="$names|$(sed "s/[\$]{{ matrix.os }}/$os/" <<< "$NAME")"
done
ok "the test job has an explicit name" test -n "$NAME"
ok "the two checks are exactly test (ubuntu-latest) and test (macos-latest)" test "$names" = "|test (ubuntu-latest)|test (macos-latest)"

echo "-- runs-on"
ok "runs-on is an expression" test -n "$RUNS_ON"
ok "push to main: macOS runs on the Mini" test "$(runs_on macos-latest push none)" = "$MINI"
ok "same-repo pull request by a user: macOS runs on the Mini" test "$(runs_on macos-latest pull_request o/r User:owner)" = "$MINI"
ok "Dependabot pull request (same repo, a bot): macOS stays hosted" test "$(runs_on macos-latest pull_request o/r 'Bot:dependabot[bot]')" = "macos-latest"
ok "another bot's same-repo pull request: macOS stays hosted" test "$(runs_on macos-latest pull_request o/r Bot:some-app)" = "macos-latest"
ok "same-repo pull request with no readable author: macOS stays hosted" test "$(runs_on macos-latest pull_request o/r none)" = "macos-latest"
ok "fork pull request by a user: macOS stays hosted" test "$(runs_on macos-latest pull_request someone/r User:outsider)" = "macos-latest"
ok "pull request with no head repository (deleted fork): macOS stays hosted" test "$(runs_on macos-latest pull_request null)" = "macos-latest"
ok "pull request with no head data at all: macOS stays hosted" test "$(runs_on macos-latest pull_request none)" = "macos-latest"
ok "an event the workflow does not list: macOS stays hosted" test "$(runs_on macos-latest workflow_dispatch none)" = "macos-latest"
ok "merge queue group: macOS runs on the Mini, not on a hosted runner GitHub may fail to supply" test "$(runs_on macos-latest merge_group none)" = "$MINI"
ok "ubuntu on push" test "$(runs_on ubuntu-latest push none)" = "ubuntu-latest"
ok "ubuntu on a same-repo pull request" test "$(runs_on ubuntu-latest pull_request o/r)" = "ubuntu-latest"
ok "ubuntu on a fork pull request" test "$(runs_on ubuntu-latest pull_request someone/r)" = "ubuntu-latest"
ok "ubuntu on a merge queue group" test "$(runs_on ubuntu-latest merge_group none)" = "ubuntu-latest"
ok "ubuntu on a Dependabot pull request" test "$(runs_on ubuntu-latest pull_request o/r 'Bot:dependabot[bot]')" = "ubuntu-latest"
OTHERS="$(job public-safety; job windows; job gitleaks)"
ok "no other job in ci.yml names a self-hosted label" lacks 'self-hosted' "$OTHERS"
ok "the other jobs run on hosted runners" test "$(grep -c 'runs-on: \(ubuntu\|windows\)-latest' <<< "$OTHERS")" = 3

echo "-- the self-hosted label appears once"
WF_DIR="$(dirname "$WF")"
LABEL_LINES="$(grep -n 'self-hosted' "$WF_DIR"/*.yml | grep -v "runner\.environment == 'self-hosted'" | grep -v -e '--cache-key')"
ok "exactly one workflow line names the self-hosted label" test "$(grep -c . <<< "$LABEL_LINES")" = 1
ok "that line is the runs-on of the test job in ci.yml" has "^$WF_DIR/$(basename "$WF"):[0-9]+:    runs-on: " "$LABEL_LINES"
OTHER_RUNS_ON="$(for f in "$WF_DIR"/*.yml; do [ "$f" = "$WF" ] || grep -hE '^ +runs[-_]on: .+' "$f"; done | grep -vE "ubuntu-latest|fromJSON\(inputs\.runs-on\)")"
ok "no other workflow sets a runs-on or runs_on that is not hosted or an input" test -z "$OTHER_RUNS_ON"
CALLER_DEFAULT="$(awk '/^      runs-on:$/ { on = 1; next } on && /default:/ { print; exit }' "$WF_DIR/claude-review.yml")"
ok "the claude-review runs-on input defaults to a hosted label" test "$CALLER_DEFAULT" = "        default: '\"ubuntu-latest\"'"

echo "-- merge queue"
TRIGGERS="$(awk '/^on:/ { on = 1; next } on && /^[a-z]/ { exit } on' "$WF")"
ok "ci.yml runs on pull_request" has '^  pull_request:' "$TRIGGERS"
ok "ci.yml runs on push to main" has '^  push:' "$TRIGGERS"
ok "ci.yml runs on merge_group" has '^  merge_group:' "$TRIGGERS"
for required in test public-safety gitleaks; do
  ok "required check job $required is in ci.yml" test -n "$(job "$required")"
done
ok "public-safety takes its base from the merge group, not the merge commit" has 'ref: \$\{\{ github\.event\.pull_request\.base\.sha \|\| github\.event\.merge_group\.base_sha \|\| github\.sha \}\}' "$(job public-safety)"
ok "no job is limited to pull_request events, so every check reports for a merge group" lacks "github.event_name == 'pull_request'" "$(job gitleaks; job public-safety; job windows)"

echo "-- a push to main does not repeat the tests a merge group passed"
DEDUPE="$(job dedupe)"
DEDUPE_IF="$(sed -n 's/^    if: //p' <<< "$DEDUPE" | head -1)"
TEST_IF="$(expr_of "$(setting if)")"
dedupe_runs() { evaluate "$DEDUPE_IF" "{\"github\":{\"event_name\":\"$1\"}}"; }
test_runs() {
  local cancelled=false
  [ "${3:-}" = cancelled ] && cancelled=true
  evaluate "$TEST_IF" "{\"github\":{\"event_name\":\"$1\"},\"needs\":{\"dedupe\":{\"outputs\":$2}},\"__cancelled\":$cancelled}"
}
ok "ci.yml has a dedupe job" test -n "$DEDUPE"
ok "dedupe runs on a push" test "$(dedupe_runs push)" = True
ok "dedupe does not run on a pull request" test "$(dedupe_runs pull_request)" = False
ok "dedupe does not run on a merge group" test "$(dedupe_runs merge_group)" = False
ok "dedupe runs on a hosted runner" has '^    runs-on: ubuntu-latest$' "$DEDUPE"
ok "dedupe may read Actions runs and the checkout, nothing else" test "$(sed -n '/^    permissions:$/,/^    [a-z]/p' <<< "$DEDUPE" | grep -c '^      ')" = 2
ok "dedupe has actions: read" has '^      actions: read$' "$DEDUPE"
ok "dedupe has contents: read" has '^      contents: read$' "$DEDUPE"
ok "dedupe passes the repository and the pushed SHA and names ci.yml" has 'scripts/ci-push-dedupe\.sh .*"\$GITHUB_REPOSITORY" "\$GITHUB_SHA" ci\.yml ' "$DEDUPE"
ok "dedupe exposes the script's skip output" has 'skip: \$\{\{ steps\.dedupe\.outputs\.skip \}\}' "$DEDUPE"
ok "the step that sets that output has the id dedupe" has '^        id: dedupe$' "$DEDUPE"
DEDUPE_CALL="$(grep 'scripts/ci-push-dedupe.sh ' <<< "$DEDUPE")"
ok "dedupe is limited to 10 minutes, the only bound on a hung API request" test "$(sed -n 's/^    timeout-minutes: //p' <<< "$DEDUPE")" -le 10
has_fixed() { grep -qF -- "$1" <<< "$2"; }
CACHE_KEY_TEMPLATE="$(job test | sed -n 's/^ *key: \(dnw-drive-.*\)$/\1/p' | head -1)"
HASH_EXPR="$(grep -o '[$]{{ hashFiles([^}]*}}' <<< "$CACHE_KEY_TEMPLATE")"
HASHED_FILE="$(sed "s/.*hashFiles('\([^']*\)').*/\1/" <<< "$HASH_EXPR")"
cache_key_for() { sed -e "s/[$]{{ runner.os }}/$1/" -e "s/[$]{{ runner.arch }}/$2/" -e "s/[$]{{ runner.environment }}/$3/" -e 's/[$]{{ hashFiles([^}]*}}/$DRIVE_LOCK_HASH/' <<< "$CACHE_KEY_TEMPLATE"; }
ok "the test job restores the drive runtime cache under a key hashed from one file" test -n "$HASHED_FILE" -a -n "$CACHE_KEY_TEMPLATE"
ok "dedupe checks out its script and that file, and nothing else" test "$(sed -n '/sparse-checkout: |/,/sparse-checkout-cone-mode/p' <<< "$DEDUPE" | grep -c '^            ')" = 2
ok "the checkout lists the file the cache key is hashed from" has_fixed "            $HASHED_FILE" "$DEDUPE"
ok "the checkout lists the script" has_fixed "            scripts/ci-push-dedupe.sh" "$DEDUPE"
ok "dedupe hashes that file the way the cache key does" has_fixed "DRIVE_LOCK_HASH: $HASH_EXPR" "$DEDUPE"
ok "dedupe looks in the ref that was pushed" has_fixed '--cache-ref "$GITHUB_REF"' "$DEDUPE_CALL"
ok "dedupe needs the Linux cache a push run on a hosted runner saves" has_fixed "--cache-key \"$(cache_key_for Linux X64 github-hosted)\"" "$DEDUPE_CALL"
ok "dedupe needs the macOS cache a push run on the Mini saves" has_fixed "--cache-key \"$(cache_key_for macOS ARM64 self-hosted)\"" "$DEDUPE_CALL"
ok "dedupe asks for those two caches and no other" test "$(grep -o -e '--cache-key' <<< "$DEDUPE_CALL" | grep -c .)" = 2
for os in $(job test | sed -n 's/^        os: \[\(.*\)\]$/\1/p' | tr -d ','); do
  ok "dedupe asks for the required check test ($os)" has "'test \\($os\\)'" "$DEDUPE_CALL"
done
ok "dedupe asks for exactly the required test checks and no other job" test "$(grep -o "'[^']*'" <<< "$DEDUPE_CALL" | tr '\n' '|')" = "'test (ubuntu-latest)'|'test (macos-latest)'|"
ok "the test job needs dedupe" has '^    needs: dedupe$' "$(job test)"
ok "a push whose dedupe said skip=true skips the tests" test "$(test_runs push '{"skip":"true"}')" = False
ok "a push whose dedupe said skip=false runs the tests" test "$(test_runs push '{"skip":"false"}')" = True
ok "a push whose dedupe has no output (it failed) runs the tests" test "$(test_runs push '{}')" = True
ok "a pull request, where dedupe is skipped, runs the tests" test "$(test_runs pull_request '{}')" = True
ok "a merge group, where dedupe is skipped, runs the tests" test "$(test_runs merge_group '{}')" = True
ok "a cancelled run does not start the tests" test "$(test_runs push '{"skip":"false"}' cancelled)" = False
ok "public-safety, windows and gitleaks do not wait for dedupe" lacks 'dedupe' "$OTHERS"

echo "-- steps that cannot run on the Mini"
SUDO_UNGUARDED="$(steps_of | awk -v RS='\036' '/sudo / && !/if: .*runner\.environment == .github-hosted./')"
ok "every step that runs sudo is hosted-only" test -z "$SUDO_UNGUARDED"
ok "the Spotlight step is still there for hosted macOS" has 'sudo mdutil -a -i off' "$(steps_of)"

echo "-- no state left on a self-hosted runner"
ENV_STEP="$(step_with 'name: Keep temp files and package caches inside the job')"
ok "a self-hosted-only step sets the job-local locations" has "if: runner.environment == 'self-hosted'" "$ENV_STEP"
ok "the job gets its own temp directory in the per-user temp directory, as on a hosted runner" has 'jobtmp="\$\(mktemp -d "\$\(getconf DARWIN_USER_TEMP_DIR\)dnw-ci\.XXXXXX"\)"' "$ENV_STEP"
ok "TMPDIR points at it" has 'TMPDIR=\$jobtmp"' "$ENV_STEP"
ok "TMPDIR is not under RUNNER_TEMP, which is inside the runner user's home (team-security refuses a scratch directory there)" lacks 'TMPDIR=\$RUNNER_TEMP' "$ENV_STEP"
ok "its path is exported for the cleanup step" has 'DNW_JOB_TMP=\$jobtmp"' "$ENV_STEP"
CLEAN_STEP="$(step_with 'name: Remove the job temp directory')"
ok "a final self-hosted step removes it even when the job failed or was cancelled" has "if: always\\(\\) && runner.environment == 'self-hosted'" "$CLEAN_STEP"
ok "it removes only the directory this job made" has 'rm -rf "\$DNW_JOB_TMP"' "$CLEAN_STEP"
ok "it never runs when DNW_JOB_TMP is unset" has '\[ -n "\$\{DNW_JOB_TMP:-\}" \]' "$CLEAN_STEP"
ok "it is the last step" before "$(step_index 'name: Changelog fragments')" "$(step_index 'name: Remove the job temp directory')"
ok "the npm cache is under RUNNER_TEMP" has 'npm_config_cache=\$RUNNER_TEMP/' "$ENV_STEP"
ok "the uv cache is under RUNNER_TEMP" has 'UV_CACHE_DIR=\$RUNNER_TEMP/' "$ENV_STEP"
ok "that step comes after setup-uv, so nothing setup-uv exports overrides it" before "$(step_index 'astral-sh/setup-uv')" "$(step_index 'name: Keep temp files')"
ok "that step comes before the Tests step" before "$(step_index 'name: Keep temp files')" "$(step_index 'name: Tests')"
CACHE_STEP="$(step_with 'name: Restore drive runtime')"
ok "the drive runtime cache key is split by runner environment" has 'key: dnw-drive-.*runner\.environment' "$CACHE_STEP"
ok "the drive runtime cache key is split by architecture" has 'key: dnw-drive-.*runner\.arch' "$CACHE_STEP"

echo "-- Linux tests run without a terminal"
LINUX_TESTS="$(step_with 'name: Tests without a terminal')"
ok "the Linux Tests step is Linux only" has "if: runner.os == 'Linux'" "$LINUX_TESTS"
ok "the other Tests step is not Linux" has "if: runner.os != 'Linux'" "$(step_with 'name: Tests')"
ok "run-all.sh runs under setsid -w, with no controlling terminal" has 'setsid -w \./tests/run-all\.sh' "$LINUX_TESTS"
ok "stdin is /dev/null" has '</dev/null' "$LINUX_TESTS"
ok "TMPDIR is a symlink to the real directory, as /var is on macOS" has 'ln -s "\$real" "\$real\.link"' "$LINUX_TESTS"
ok "TMPDIR is outside the runner's home, which team-security refuses as a scratch directory" has 'mktemp -d /tmp/' "$LINUX_TESTS"
ok "TMPDIR has a trailing slash, as on macOS, and is set for the run" has 'TMPDIR="\$real\.link/" setsid' "$LINUX_TESTS"
ok "the Linux Tests step is before the changelog check" before "$(step_index 'name: Tests without a terminal')" "$(step_index 'name: Changelog fragments')"

echo "-- steps do not depend on the event, except the one that picks the touched suites"
SCOPE_STEP="$(step_with 'name: Pick the suites this pull request touches')"
EVENT_READERS="$(steps_of | awk -v RS='\036' '/github\.event_name/ { n++ } END { print n + 0 }')"
ok "exactly one step of the test job reads github.event_name, so a merge group on the Mini gets the same steps as a push" test "$EVENT_READERS" = 1
ok "that step is the one that picks the touched suites" has 'github\.event_name' "$SCOPE_STEP"
ok "the Mini runs 6 suites at once for a merge group too" test "$(jobs_value macos-latest self-hosted)" = "6"

echo "-- the macOS leg of a pull request runs the touched suites"
WORKT="$(mktemp -d)"
trap 'rm -rf "$WORKT"' EXIT
run_block() { awk '/^        run: \|$/ { on = 1; next } on && /^          / { sub(/^          /, ""); print; next } on { exit }' <<< "$1"; }
TESTS_STEP="$(step_with 'name: Tests')"
TESTS_RUN="$(run_block "$TESTS_STEP")"
SCOPE_RUN="$(run_block "$SCOPE_STEP")"
SCOPE_IF="$(sed -n 's/^        if: //p' <<< "$SCOPE_STEP" | head -1)"
scope_runs() { evaluate "$SCOPE_IF" "{\"github\":{\"event_name\":\"$1\"},\"matrix\":{\"os\":\"$2\"}}"; }
tests_args() {
  rm -rf "$WORKT/run"
  mkdir -p "$WORKT/run/tests"
  printf '#!/bin/bash\nfor a in "$@"; do printf "[%%s]" "$a"; done\n' > "$WORKT/run/tests/run-all.sh"
  chmod +x "$WORKT/run/tests/run-all.sh"
  (cd "$WORKT/run" && SUITES="$1" bash -c "$TESTS_RUN")
}
ok "the test job has a step that picks the suites" test -n "$SCOPE_STEP"
ok "that step has the id scope, which the Tests step reads" has '^        id: scope$' "$SCOPE_STEP"
ok "it runs on a pull request for the macOS entry" test "$(scope_runs pull_request macos-latest)" = True
ok "it is skipped on a pull request for the Ubuntu entry, which runs the full suite" test "$(scope_runs pull_request ubuntu-latest)" = False
ok "it is skipped on a merge group for macOS, which runs the full suite" test "$(scope_runs merge_group macos-latest)" = False
ok "it is skipped on a merge group for Ubuntu" test "$(scope_runs merge_group ubuntu-latest)" = False
ok "it is skipped on a push for macOS, which runs the full suite" test "$(scope_runs push macos-latest)" = False
ok "it is skipped on an event the workflow does not list" test "$(scope_runs workflow_dispatch macos-latest)" = False
ok "it fails when the checkout is not a merge commit, since HEAD^1 would then be no base" has "git rev-parse --verify --quiet 'HEAD\\^2' > /dev/null \\|\\| \\{ .*exit 1; \\}" "$SCOPE_STEP"
ok "it diffs the merge commit against its first parent, listing a rename as both paths" has 'git diff --no-renames --name-only HEAD\^1 HEAD' "$SCOPE_STEP"
ok "it gives the paths to the script on stdin" has '\| scripts/ci-touched-suites\.sh' "$SCOPE_STEP"
ok "it sets the suites output" has 'echo "suites=\$suites" >> "\$GITHUB_OUTPUT"' "$SCOPE_STEP"
ok "the checkout is two commits deep, so the first parent of the merge commit is there" has 'fetch-depth: 2' "$(step_with 'actions/checkout')"
ok "the Tests step gets the suites through an environment variable" has 'SUITES: \$\{\{ steps\.scope\.outputs\.suites \}\}' "$TESTS_STEP"
ok "no expression sits inside the script text of the Tests step" lacks '\$\{\{' "$TESTS_RUN"
ok "no expression sits inside the script text of the step that picks the suites" lacks '\$\{\{' "$SCOPE_RUN"
ok "with no list (not a pull request) the Tests step runs the whole suite" test "$(tests_args '')" = ""
ok "with the list full the Tests step runs the whole suite" test "$(tests_args full)" = ""
ok "with a list the Tests step passes it to --only as one argument" test "$(tests_args 'a_test.sh,b_test.sh')" = "[--only][a_test.sh,b_test.sh]"
ok "a list with shell syntax in it stays one argument" test "$(tests_args 'a b;$(id)')" = '[--only][a b;$(id)]'
ok "the step that picks the suites is before the Tests step that reads its output" before "$(step_index 'name: Pick the suites this pull request touches')" "$(step_index 'name: Tests')"
ok "the step that picks the suites is after the checkout" before "$(step_index 'actions/checkout')" "$(step_index 'name: Pick the suites this pull request touches')"
tgit() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
build_pr_repo() {
  rm -rf "$WORKT/pr"
  mkdir -p "$WORKT/pr/scripts"
  (
    cd "$WORKT/pr" || exit 1
    tgit init -q
    tgit symbolic-ref HEAD refs/heads/main
    printf '%s\n' "$1" > scripts/ci-touched-suites.sh
    chmod +x scripts/ci-touched-suites.sh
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
run_scope_step() {
  : > "$WORKT/out"
  : > "$WORKT/stdin"
  STEP_RC=0
  (cd "$WORKT/pr" && PATH="${STEP_BIN:+$STEP_BIN:}$PATH" GITHUB_OUTPUT="$WORKT/out" STUB_STDIN="$WORKT/stdin" bash -e -c "$SCOPE_RUN" > /dev/null 2>&1) || STEP_RC=$?
}
STUB_OK='#!/bin/bash
cat > "$STUB_STDIN"
echo a_test.sh'
STUB_FAIL='#!/bin/bash
cat > /dev/null
exit 3'
build_pr_repo "$STUB_OK"
run_scope_step
ok "run on a merge commit, the step sets the suites output" test "$STEP_RC:$(cat "$WORKT/out")" = "0:suites=a_test.sh"
ok "it gives the script the pull request's own changes, with a rename as both paths, and not what main did meanwhile" test "$(tr '\n' ' ' < "$WORKT/stdin")" = "f1.txt new.txt old.txt "
(cd "$WORKT/pr" && tgit checkout -q --detach feature)
run_scope_step
ok "run on a checkout that is not a merge commit, the step fails and sets no output" test "$([ "$STEP_RC" -ne 0 ] && echo failed):$(cat "$WORKT/out")" = "failed:"
build_pr_repo "$STUB_FAIL"
run_scope_step
ok "when the script fails the step fails and sets no output" test "$([ "$STEP_RC" -ne 0 ] && echo failed):$(cat "$WORKT/out")" = "failed:"
build_pr_repo "$STUB_OK"
mkdir -p "$WORKT/failing-diff"
printf '#!/bin/bash\nif [ "$1" = diff ]; then exit 1; fi\nexec %s "$@"\n' "$(command -v git)" > "$WORKT/failing-diff/git"
chmod +x "$WORKT/failing-diff/git"
STEP_BIN="$WORKT/failing-diff" run_scope_step
ok "when the diff fails the step fails and sets no output" test "$([ "$STEP_RC" -ne 0 ] && echo failed):$(cat "$WORKT/out")" = "failed:"
ok "the Linux Tests step never takes a list, so Ubuntu runs the whole suite on every event" lacks 'only|SUITES' "$LINUX_TESTS"
ok "the test job's if reads no matrix value, so each leg reports under its own name" lacks 'matrix' "$(setting if)"
ok "the test job's if does not read the event, so no pull request skips a leg" lacks 'github\.event_name' "$(setting if)"
ok "the test job has no other job-level condition" test "$(job test | grep -c '^    if: ')" = 1

echo "-- JOBS"
ok "Ubuntu leaves JOBS to the core count" test "$(jobs_value ubuntu-latest github-hosted)" = ""
ok "hosted macOS runs 4 suites at once (3 cores)" test "$(jobs_value macos-latest github-hosted)" = "4"
ok "the Mini runs 6 suites at once (10 cores shared with the owner's services)" test "$(jobs_value macos-latest self-hosted)" = "6"

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all ci workflow checks passed"
