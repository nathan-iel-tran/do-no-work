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
steps_of() { job shard | awk '/^      - / { if (n) printf "%s\036", cur; cur = ""; n = 1 } n { cur = cur $0 "\n" } END { if (n) printf "%s\036", cur }'; }
step_with() { steps_of | awk -v RS='\036' -v pat="$1" 'index($0, pat) { printf "%s", $0; exit }'; }
step_index() { steps_of | awk -v RS='\036' -v pat="$1" 'index($0, pat) { print NR; exit }'; }
setting() { job "${2:-shard}" | sed -n "s/^    $1: //p" | head -1; }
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
env["always"] = lambda: True
env["__builtins__"] = {}
try:
    out = eval(sys.argv[1].replace("!cancelled()", "(not cancelled())").replace("&&", " and ").replace("||", " or "), env)
except Exception as e:
    print("ERROR %s: %s" % (type(e).__name__, e)); sys.exit(0)
if out is NULL: out = ""
print(",".join(out) if isinstance(out, list) else out)
'
evaluate() { python3 -I -c "$EXPRESSION_INTERPRETER_PY" "$1" "$2"; }

ROWS="$(job shard | sed -n 's/^ *- { os: \([a-z-]*\), part: \([0-9]*\), parts: \([0-9]*\) }$/\1 \2 \3/p')"
parts_of() { awk -v os="$1" '$1 == os { print $3; exit }' <<< "$ROWS"; }
incomplete() { ! rows_complete "$@"; }
rows_complete() {
  awk -v os="$1" '
    $1 == os { n++; if (P == "") P = $3; if ($3 != P || $2 != n) bad = 1 }
    END { exit (bad || n == 0 || n != P) ? 1 : 0 }' <<< "$ROWS"
}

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
NAME="$(setting name test)"
names=""
for os in $(job test | sed -n 's/^        os: \[\(.*\)\]$/\1/p' | tr -d ','); do
  names="$names|$(sed "s/[\$]{{ matrix.os }}/$os/" <<< "$NAME")"
done
ok "the test job has an explicit name" test -n "$NAME"
ok "the two checks are exactly test (ubuntu-latest) and test (macos-latest)" test "$names" = "|test (ubuntu-latest)|test (macos-latest)"

echo "-- runs-on"
ok "runs-on is an expression" test -n "$RUNS_ON"
ok "push to main: macOS runs on the Mini" test "$(runs_on macos-latest push none)" = "$MINI"
ok "same-repo pull request by a user: macOS runs hosted" test "$(runs_on macos-latest pull_request o/r User:owner)" = "macos-latest"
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
LABEL_LINES="$(grep -n 'self-hosted' "$WF_DIR"/*.yml | grep -v "runner\.environment == 'self-hosted'" | grep -v -F '"$RUNNER_ENVIRONMENT" = self-hosted')"
ok "exactly one workflow line names the self-hosted label" test "$(grep -c . <<< "$LABEL_LINES")" = 1
ok "that line is the runs-on of the shard job in ci.yml" has "^$WF_DIR/$(basename "$WF"):[0-9]+:    runs-on: " "$LABEL_LINES"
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

echo "-- the tests run in parts"
ok "the shard job has a matrix row for every OS the required checks name" test "$(awk '{ print $1 }' <<< "$ROWS" | sort -u | tr '\n' ' ')" = "macos-latest ubuntu-latest "
ok "ubuntu-latest rows are parts 1 to n of the same n" rows_complete ubuntu-latest
ok "macos-latest rows are parts 1 to n of the same n" rows_complete macos-latest
ok "ubuntu-latest runs in 4 parts" test "$(parts_of ubuntu-latest)" = 4
ok "macos-latest runs in 2 parts" test "$(parts_of macos-latest)" = 2
ROWS_SAVED="$ROWS"
ROWS="$(sed '$d' <<< "$ROWS_SAVED")"
ok "a missing last row is caught" incomplete macos-latest
ROWS="$(sed 's/^macos-latest 2 2$/macos-latest 2 3/' <<< "$ROWS_SAVED")"
ok "a row whose n disagrees is caught" incomplete macos-latest
ROWS="$(sed 's/^ubuntu-latest 2 4$/ubuntu-latest 1 4/' <<< "$ROWS_SAVED")"
ok "a repeated part is caught" incomplete ubuntu-latest
ROWS="$(grep -v '^ubuntu-latest 4 4$' <<< "$ROWS_SAVED")"
ok "a missing ubuntu part 4 is caught" incomplete ubuntu-latest
ROWS="$ROWS_SAVED"
ok "no job is named like a required check except the aggregator" test "$(grep -c '^    name: test (' "$WF")" = 1
ok "the shard job is not named test" lacks '^    name: test' "$(job shard)"
ok "the shard job name carries the part" has '^    name: shard \(\$\{\{ matrix\.os \}\} \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}\)$' "$(job shard)"
STATIC="$(job static)"
ok "a static job checks that the parts cover every suite, for every part count in the matrix" test "$(grep -c 'run-all\.sh --check-parts' <<< "$STATIC")" = 2
ok "the static job checks the Ubuntu part count" has 'run-all\.sh --check-parts 4$' "$STATIC"
ok "the static job checks the macOS part count with the macOS seconds" has 'SUITE_SECONDS=tests/suite-seconds\.txt \./tests/run-all\.sh --check-parts 2$' "$STATIC"
ok "the static job runs the shell syntax check" has 'bash -n' "$STATIC"
ok "the static job runs the changelog check" has 'scripts/changelog\.sh check' "$STATIC"
STATIC_IF="$(expr_of "$(setting if static)")"
static_runs() { evaluate "$STATIC_IF" "{\"needs\":{\"dedupe\":{\"outputs\":$1}},\"__cancelled\":false}"; }
ok "the static job runs on a pull request, where dedupe is skipped" test "$(static_runs '{}')" = True
ok "the static job runs on a push whose dedupe said skip=false" test "$(static_runs '{"skip":"false"}')" = True
ok "the static job is skipped on a push whose merge group already passed" test "$(static_runs '{"skip":"true"}')" = False
ok "no shard step runs the parts or changelog checks" lacks '--check-parts|changelog\.sh check' "$(job shard)"
SYNTAX_STEP="$(step_with 'name: Shell syntax on the macOS shell')"
ok "macOS part 1 runs the syntax check with its own bash" has "if: runner.os == 'macOS' && matrix.part == 1" "$SYNTAX_STEP"
ok "that step runs bash -n over the scripts" has 'bash -n' "$SYNTAX_STEP"
ok "the Tests step runs only its part" has 'run-all\.sh --part "\$PART"' "$(step_with 'name: Tests')"
ok "the Linux Tests step runs only its part" has 'setsid -w \./tests/run-all\.sh --part "\$PART" </dev/null' "$(step_with 'name: Tests without a terminal')"
ok "PART is the matrix part over the part count (Tests)" has 'PART: \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}' "$(step_with 'name: Tests')"
ok "PART is the matrix part over the part count (Linux)" has 'PART: \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}' "$(step_with 'name: Tests without a terminal')"
AGG="$(job test)"
AGG_IF="$(expr_of "$(setting if test)")"
agg_runs() {
  local outputs="${2:-}"
  [ -n "$outputs" ] || outputs='{}'
  evaluate "$AGG_IF" "{\"needs\":{\"dedupe\":{\"outputs\":$outputs}},\"__cancelled\":$1}"
}
ok "the required checks come from one job named test (<os>) over exactly the two OSes" test "$(sed -n 's/^        os: \[\(.*\)\]$/\1/p' <<< "$AGG")" = "ubuntu-latest, macos-latest"
ok "test (<os>) needs the dedupe, static and shard jobs" has '^    needs: \[dedupe, static, shard\]$' "$AGG"
ok "test (<os>) runs on a hosted Ubuntu runner" has '^    runs-on: ubuntu-latest$' "$AGG"
ok "test (<os>) reads the result of the shard and static jobs" has "SHARDS: \\$\\{\\{ needs\\.shard\\.result == 'success' && needs\\.static\\.result == 'success' && 'success' \\|\\| 'failure' \\}\\}" "$AGG"
AGG_RUN="$(awk '/^        run: [|]$/ { on = 1; next } on && !/^          / { exit } on { sub(/^          /, ""); print }' <<< "$AGG")"
agg_exit() { SHARDS="$1" bash -c "$AGG_RUN" > /dev/null 2>&1; echo $?; }
SHARDS_EXPR="$(expr_of "$(grep 'SHARDS: ' <<< "$AGG")")"
combined() { evaluate "$SHARDS_EXPR" "{\"needs\":{\"shard\":{\"result\":\"$1\"},\"static\":{\"result\":\"$2\"}}}"; }
ok "the aggregator reads success when static and the shards succeeded" test "$(combined success success)" = success
for bad in failure cancelled skipped; do
  ok "the aggregator reads failure when static is $bad and every shard passed" test "$(combined success $bad)" = failure
  ok "the aggregator reads failure when the shards are $bad and static passed" test "$(combined $bad success)" = failure
done
ok "test (<os>) has a script to run" test -n "$AGG_RUN"
ok "test (<os>) passes when every shard job succeeded" test "$(agg_exit success)" = 0
for result in failure cancelled skipped ""; do
  ok "test (<os>) fails when the shard result is '$result'" test "$(agg_exit "$result")" = 1
done
ok "test (<os>) still runs when a shard failed, so a red shard is a red check and never a skipped one" test "$(agg_runs false)" = True
ok "test (<os>) runs in a cancelled run too, where it fails, so a cancelled run never leaves a skipped required check" test "$(agg_runs true)" = True
ok "test (<os>) is skipped, as the shards are, on a push whose merge group already passed" test "$(agg_runs false '{"skip":"true"}')" = False
ok "test (<os>) runs on a push whose dedupe said skip=false" test "$(agg_runs false '{"skip":"false"}')" = True
ok "test (<os>) is not skipped by the default success() condition" lacks '^    if: success\(\)' "$AGG"

echo "-- a push to main does not repeat the tests a merge group passed"
DEDUPE="$(job dedupe)"
DEDUPE_IF="$(sed -n 's/^    if: //p' <<< "$DEDUPE" | head -1)"
TEST_IF="$(expr_of "$(setting if shard)")"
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
CACHE_KEY_TEMPLATE="$(job shard | sed -n 's/^ *key: \(dnw-drive-.*\)$/\1/p' | head -1)"
HASH_EXPR="$(grep -o '[$]{{ hashFiles([^}]*}}' <<< "$CACHE_KEY_TEMPLATE")"
HASHED_FILE="$(sed "s/.*hashFiles('\([^']*\)').*/\1/" <<< "$HASH_EXPR")"
cache_key_for() { sed -e "s/[$]{{ runner.os }}/$1/" -e "s/[$]{{ runner.arch }}/$2/" -e "s/[$]{{ runner.environment }}/$3/" -e 's/[$]{{ hashFiles([^}]*}}/$DRIVE_LOCK_HASH/' <<< "$CACHE_KEY_TEMPLATE"; }
ok "the shard job restores the drive runtime cache under a key hashed from one file" test -n "$HASHED_FILE" -a -n "$CACHE_KEY_TEMPLATE"
ok "dedupe checks out its script and that file, and nothing else" test "$(sed -n '/sparse-checkout: |/,/sparse-checkout-cone-mode/p' <<< "$DEDUPE" | grep -c '^            ')" = 2
ok "the checkout lists the file the cache key is hashed from" has_fixed "            $HASHED_FILE" "$DEDUPE"
ok "the checkout lists the script" has_fixed "            scripts/ci-push-dedupe.sh" "$DEDUPE"
ok "dedupe hashes that file the way the cache key does" has_fixed "DRIVE_LOCK_HASH: $HASH_EXPR" "$DEDUPE"
ok "dedupe looks in the ref that was pushed" has_fixed '--cache-ref "$GITHUB_REF"' "$DEDUPE_CALL"
ok "dedupe needs the Linux cache a push run on a hosted runner saves" has_fixed "--cache-key \"$(cache_key_for Linux X64 github-hosted)\"" "$DEDUPE_CALL"
ok "dedupe does not need a macOS cache, which the Mini no longer saves" lacks 'self-hosted' "$DEDUPE_CALL"
ok "dedupe asks for the Linux cache and no other" test "$(grep -o -e '--cache-key' <<< "$DEDUPE_CALL" | grep -c .)" = 1
for os in $(job test | sed -n 's/^        os: \[\(.*\)\]$/\1/p' | tr -d ','); do
  ok "dedupe asks for the required check test ($os)" has "'test \\($os\\)'" "$DEDUPE_CALL"
done
ok "dedupe asks for exactly the required test checks and no other job" test "$(grep -o "'[^']*'" <<< "$DEDUPE_CALL" | tr '\n' '|')" = "'test (ubuntu-latest)'|'test (macos-latest)'|"
ok "the shard job needs dedupe" has '^    needs: dedupe$' "$(job shard)"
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
ok "it is the last step" test "$(step_index 'name: Remove the job temp directory')" = "$(steps_of | awk -v RS='\036' 'NF { n++ } END { print n }')"
ok "the npm cache is under RUNNER_TEMP" has 'npm_config_cache=\$RUNNER_TEMP/' "$ENV_STEP"
ok "the uv cache is under RUNNER_TEMP" has 'UV_CACHE_DIR=\$RUNNER_TEMP/' "$ENV_STEP"
ok "that step comes after setup-uv, so nothing setup-uv exports overrides it" before "$(step_index 'astral-sh/setup-uv')" "$(step_index 'name: Keep temp files')"
ok "that step comes before the Tests step" before "$(step_index 'name: Keep temp files')" "$(step_index 'name: Tests')"
CACHE_STEP="$(step_with 'name: Restore drive runtime')"
ok "the drive runtime cache key is split by runner environment" has 'key: dnw-drive-.*runner\.environment' "$CACHE_STEP"
ok "the drive runtime cache key is split by architecture" has 'key: dnw-drive-.*runner\.arch' "$CACHE_STEP"
ok "the drive runtime cache is restored on hosted runners only" has "if: runner.environment == 'github-hosted'" "$CACHE_STEP"
BUILD_STEP="$(step_with 'name: Build drive runtime')"
ok "a self-hosted runner keeps the drive runtime under its own tool cache, which survives jobs" has 'RUNNER_TOOL_CACHE/dnw-drive' "$BUILD_STEP"
ok "that choice is made on the runner environment" has 'RUNNER_ENVIRONMENT' "$BUILD_STEP"
ok "a hosted runner keeps the drive runtime under RUNNER_TEMP, where the cache restores it" has 'RUNNER_TEMP/dnw-drive-runtime' "$BUILD_STEP"
ok "the chosen directory is exported as DNW_DRIVE_HOME for later steps" has 'DNW_DRIVE_HOME=.* >> "\$GITHUB_ENV"' "$BUILD_STEP"
ok "the build runs setup against the chosen directory" has 'DNW_DRIVE_HOME="\$home" DNW_DRIVE_ENGINE=drive bin/dnw-drive setup' "$BUILD_STEP"

echo "-- Linux tests run without a terminal"
LINUX_TESTS="$(step_with 'name: Tests without a terminal')"
ok "the Linux Tests step is Linux only" has "if: runner.os == 'Linux'" "$LINUX_TESTS"
ok "the other Tests step is not Linux" has "if: runner.os != 'Linux'" "$(step_with 'name: Tests')"
ok "run-all.sh runs under setsid -w, with no controlling terminal" has 'setsid -w \./tests/run-all\.sh' "$LINUX_TESTS"
ok "stdin is /dev/null" has '</dev/null' "$LINUX_TESTS"
ok "TMPDIR is a symlink to the real directory, as /var is on macOS" has 'ln -s "\$real" "\$real\.link"' "$LINUX_TESTS"
ok "TMPDIR is outside the runner's home, which team-security refuses as a scratch directory" has 'mktemp -d /tmp/' "$LINUX_TESTS"
ok "TMPDIR has a trailing slash, as on macOS, and is set for the run" has 'TMPDIR="\$real\.link/" setsid' "$LINUX_TESTS"

echo "-- steps do not depend on the event, except the one that picks the touched suites"
SCOPE_STEP="$(step_with 'name: Pick the suites this pull request touches')"
EVENT_READERS="$(steps_of | awk -v RS='\036' '/github\.event_name/ { n++ } END { print n + 0 }')"
ok "exactly one step of the shard job reads github.event_name, so a merge group on the Mini gets the same steps as a push" test "$EVENT_READERS" = 1
ok "that step is the one that picks the touched suites" has 'github\.event_name' "$SCOPE_STEP"
ok "the Mini runs 5 suites at once for a merge group too" test "$(jobs_value macos-latest self-hosted)" = "5"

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
  (cd "$WORKT/run" && SUITES="$1" PART=1/2 bash -c "$TESTS_RUN")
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
ok "with no list (not a pull request) the Tests step runs its whole part" test "$(tests_args '')" = "[--part][1/2]"
ok "with the list full the Tests step runs its whole part" test "$(tests_args full)" = "[--part][1/2]"
ok "with a list the Tests step passes it to --only as one argument" test "$(tests_args 'a_test.sh,b_test.sh')" = "[--only][a_test.sh,b_test.sh][--part][1/2]"
ok "a list with shell syntax in it stays one argument" test "$(tests_args 'a b;$(id)')" = '[--only][a b;$(id)][--part][1/2]'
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

echo "-- which runner gets which drive runtime directory"
BUILD_RUN="$(run_block "$BUILD_STEP")"
build_step_run() {
  rm -rf "$WORKT/drive"
  mkdir -p "$WORKT/drive/bin"
  : > "$WORKT/drive/env"
  : > "$WORKT/drive/setup"
  printf '#!/bin/bash\necho "$DNW_DRIVE_HOME $DNW_DRIVE_ENGINE $*" > "$SETUP_LOG"\n' > "$WORKT/drive/bin/dnw-drive"
  chmod +x "$WORKT/drive/bin/dnw-drive"
  (cd "$WORKT/drive" && RUNNER_ENVIRONMENT="$1" RUNNER_TOOL_CACHE=/tool RUNNER_TEMP=/temp GITHUB_ENV="$WORKT/drive/env" SETUP_LOG="$WORKT/drive/setup" bash -e -c "$BUILD_RUN" > /dev/null 2>&1)
  echo "$(cat "$WORKT/drive/env"):$(cat "$WORKT/drive/setup")"
}
ok "the build step has a script to run" test -n "$BUILD_RUN"
ok "the Mini (self-hosted) exports its tool cache directory and runs setup there" test "$(build_step_run self-hosted)" = "DNW_DRIVE_HOME=/tool/dnw-drive:/tool/dnw-drive drive setup"
ok "a hosted runner exports the directory the cache restores and runs setup there" test "$(build_step_run github-hosted)" = "DNW_DRIVE_HOME=/temp/dnw-drive-runtime:/temp/dnw-drive-runtime drive setup"
ok "the hosted directory is the path the cache step restores" has_fixed "path: \${{ runner.temp }}/dnw-drive-runtime" "$CACHE_STEP"

echo "-- JOBS"
ok "Ubuntu leaves JOBS to the core count" test "$(jobs_value ubuntu-latest github-hosted)" = ""
ok "hosted macOS runs 4 suites at once (3 cores)" test "$(jobs_value macos-latest github-hosted)" = "4"
ok "the Mini runs 5 suites at once per part" test "$(jobs_value macos-latest self-hosted)" = "5"
ok "the macOS parts that run at once together use the Mini's 10 cores once" test "$(( $(jobs_value macos-latest self-hosted) * $(parts_of macos-latest) ))" -le 10

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all ci workflow checks passed"
