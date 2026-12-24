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
LABEL_LINES="$(grep -n 'self-hosted' "$WF_DIR"/*.yml | grep -v "runner\.environment == 'self-hosted'")"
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
ROWS_SAVED="$ROWS"
ROWS="$(sed '$d' <<< "$ROWS_SAVED")"
ok "a missing last row is caught" incomplete macos-latest
ROWS="$(sed 's/^macos-latest 2 2$/macos-latest 2 3/' <<< "$ROWS_SAVED")"
ok "a row whose n disagrees is caught" incomplete macos-latest
ROWS="$(sed 's/^ubuntu-latest 2 2$/ubuntu-latest 1 2/' <<< "$ROWS_SAVED")"
ok "a repeated part is caught" incomplete ubuntu-latest
ROWS="$ROWS_SAVED"
ok "no job is named like a required check except the aggregator" test "$(grep -c '^    name: test (' "$WF")" = 1
ok "the shard job is not named test" lacks '^    name: test' "$(job shard)"
ok "the shard job name carries the part" has '^    name: shard \(\$\{\{ matrix\.os \}\} \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}\)$' "$(job shard)"
CHECK_STEP="$(step_with 'name: Check the parts cover every suite')"
ok "every shard checks that the parts cover every suite" has 'run-all\.sh --check-parts \$\{\{ matrix\.parts \}\}' "$CHECK_STEP"
ok "that check comes before the tests" before "$(step_index 'name: Check the parts')" "$(step_index 'name: Tests')"
ok "the Tests step runs only its part" has 'run-all\.sh --part "\$PART"' "$(step_with 'name: Tests' | head -4)"
ok "the Linux Tests step runs only its part" has 'setsid -w \./tests/run-all\.sh --part "\$PART" </dev/null' "$(step_with 'name: Tests without a terminal')"
ok "PART is the matrix part over the part count (Tests)" has 'PART: \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}' "$(step_with 'name: Tests')"
ok "PART is the matrix part over the part count (Linux)" has 'PART: \$\{\{ matrix\.part \}\}/\$\{\{ matrix\.parts \}\}' "$(step_with 'name: Tests without a terminal')"
AGG="$(job test)"
AGG_IF="$(expr_of "$(setting if test)")"
agg_runs() { evaluate "$AGG_IF" "{\"__cancelled\":$1}"; }
ok "the required checks come from one job named test (<os>) over exactly the two OSes" test "$(sed -n 's/^        os: \[\(.*\)\]$/\1/p' <<< "$AGG")" = "ubuntu-latest, macos-latest"
ok "test (<os>) needs the shard job" has '^    needs: shard$' "$AGG"
ok "test (<os>) runs on a hosted Ubuntu runner" has '^    runs-on: ubuntu-latest$' "$AGG"
ok "test (<os>) reads the result of the shard job" has 'SHARDS: \$\{\{ needs\.shard\.result \}\}' "$AGG"
AGG_RUN="$(awk '/^        run: [|]$/ { on = 1; next } on && !/^          / { exit } on { sub(/^          /, ""); print }' <<< "$AGG")"
agg_exit() { SHARDS="$1" bash -c "$AGG_RUN" > /dev/null 2>&1; echo $?; }
ok "test (<os>) has a script to run" test -n "$AGG_RUN"
ok "test (<os>) passes when every shard job succeeded" test "$(agg_exit success)" = 0
for result in failure cancelled skipped ""; do
  ok "test (<os>) fails when the shard result is '$result'" test "$(agg_exit "$result")" = 1
done
ok "test (<os>) still runs when a shard failed, so a red shard is a red check and never a skipped one" test "$(agg_runs false)" = True
ok "test (<os>) runs in a cancelled run too, where it fails, so a cancelled run never leaves a skipped required check" test "$(agg_runs true)" = True
ok "test (<os>) is not skipped by the default success() condition" lacks '^    if: success\(\)' "$AGG"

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

echo "-- steps do not depend on the event"
ok "no step of the shard job reads github.event_name, so a merge group on the Mini gets the same steps as a push" lacks 'github\.event_name' "$(steps_of)"
ok "the Mini runs 5 suites at once for a merge group too" test "$(jobs_value macos-latest self-hosted)" = "5"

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
