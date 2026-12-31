#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc, $out and $err
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRAP="$REPO/guard/gh"
LAND="$REPO/claude/skills/land/land.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME/.claude" "$TMP/real" "$TMP/w1" "$TMP/w2" "$TMP/work"
ln -s "$WRAP" "$TMP/w1/gh"
cp "$WRAP" "$TMP/w2/gh"
cd "$TMP/work" || exit 1

stub_install "$TMP/real" gh <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_LOG"
case "${1:-} ${2:-}" in
  "pr view") [ ! -e "$FAKE_DIR/view-fails" ] || { echo "no pull requests found" >&2; exit 1; }; cat "$FAKE_DIR/view" ;;
  "pr merge" | "pr -R" | "pr --squash=true") echo MERGED >>"$FAKE_LOG" ;;
  "alias list") [ ! -e "$FAKE_DIR/alias-fails" ] || exit 1; cat "$FAKE_DIR/aliases" ;;
  "shmerge "*) shift; exec sh -c 'gh pr merge "$@"' sh "$@" ;;
  "sleepy "*) trap 'echo TERM >>"$FAKE_LOG"; exit 43' TERM; : >"$2"; while :; do sleep 0.1; done ;;
  "tty ") if [ -t 0 ] && [ -t 1 ]; then echo tty=yes; else echo tty=no; fi ;;
  *)
    case "$*" in
      *annotations*) [ ! -e "$FAKE_DIR/ann-fails" ] || exit 1; cat "$FAKE_DIR/ann"; exit 0 ;;
      *statuses*) [ ! -e "$FAKE_DIR/statuses-fails" ] || exit 1; cat "$FAKE_DIR/statuses"; exit 0 ;;
    esac
    echo "out:$*"
    echo "err:$1" >&2
    [ -z "${FAKE_READ:-}" ] || echo "stdin=$(cat)"
    exit "${FAKE_RC:-0}" ;;
esac
FAKE
export FAKE_LOG="$TMP/log" FAKE_DIR="$TMP/fake"
mkdir -p "$FAKE_DIR"
: >"$FAKE_DIR/aliases"
WP="$TMP/w1:$TMP/real:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567
OTHER=1111111111111111111111111111111111111111
REV='[{"name":"REVIEWED"}]'
run_ok() { printf '{"name":"%s","status":"COMPLETED","conclusion":"%s","startedAt":"2026-01-0%sT00:00:00Z","detailsUrl":"https://github.com/o/r/actions/runs/1/job/%s"}' "$1" "$2" "$3" "${4:-2}"; }
GREEN="[$(run_ok test SUCCESS 1)]"
view() { printf '{"number":5,"url":"https://github.com/o/r/pull/5","headRefOid":"%s","labels":%s,"statusCheckRollup":%s}\n' "${3:-$SHA}" "$1" "$2" >"$FAKE_DIR/view"; }
PIN="--match-head-commit $SHA"

run() {
  : >"$FAKE_LOG"
  rc=0
  out=$(PATH="$WP" CLAUDECODE=1 "$@" 2>"$TMP/err" </dev/null) || rc=$?
  err=$(cat "$TMP/err")
}
merged() { grep -qx MERGED "$FAKE_LOG"; }
logged() { grep -qxF -- "$1" "$FAKE_LOG"; }
refused() {
  local name=$1 why=$2
  shift 2
  run "$@"
  check "refused: $name" '[ "$rc" = "${WANT_RC:-1}" ] && ! merged && [[ "$err" == *"gh guard: refused:"*"$why"* ]]'
}
allowed() {
  local name=$1
  shift
  run "$@"
  check "allowed: $name" '[ "$rc" = 0 ] && merged'
}
passes() {
  local name=$1 line=$2
  shift 2
  run "$@"
  check "passes: $name" '[ "$rc" = 0 ] && logged "$line" && [[ "$err" != *"gh guard"* ]]'
}

view "$REV" "$GREEN"
FAKE_RC=7 run gh issue list --label "a b" -L 3
check "pass-through keeps arguments, stdout, stderr and the exit code" '[ "$rc" = 7 ] && [ "$out" = "out:issue list --label a b -L 3" ] && [ "$err" = "err:issue" ]'
out=$(printf 'one\ntwo' | PATH="$WP" CLAUDECODE=1 FAKE_READ=1 gh repo list 2>/dev/null)
check "pass-through keeps stdin" '[ "$(printf "%s" "$out" | tail -n 2 | tr "\n" ,)" = "stdin=one,two" ]'
: >"$FAKE_LOG"
env -u CLAUDECODE PATH="$WP" gh pr merge 5 --admin </dev/null >/dev/null 2>&1
check "outside a session a merge is untouched" 'merged && logged "pr merge 5 --admin" && ! grep -q "pr view" "$FAKE_LOG"'
: >"$FAKE_LOG"
CLAUDECODE="" PATH="$WP" gh pr merge 5 --admin </dev/null >/dev/null 2>&1
check "an empty CLAUDECODE is outside a session" 'merged'

: >"$FAKE_LOG"
PATH="$WP" CLAUDECODE=1 gh sleepy "$TMP/ready" </dev/null >/dev/null 2>&1 &
pid=$!
for _ in $(seq 1 100); do [ -e "$TMP/ready" ] && break; sleep 0.1; done
kill -TERM "$pid"
rc=0
wait "$pid" || rc=$?
check "a signal sent to the wrapper's pid reaches gh" '[ "$rc" = 43 ] && logged TERM'
out=$(PATH="$WP" CLAUDECODE=1 python3 -c 'import pty, sys; pty.spawn(sys.argv[1:])' gh tty 2>&1 </dev/null)
check "the terminal is passed on" '[[ "$out" == *"tty=yes"* ]]'

: >"$FAKE_LOG"
PATH="$TMP/w1:$TMP/w2:$TMP/real:$PATH" CLAUDECODE=1 gh issue list </dev/null >/dev/null 2>&1
check "two wrapper copies reach the real gh once" '[ "$(grep -c "" "$FAKE_LOG")" = 1 ]'
rc=0
err=$(PATH="$TMP/w1:$TMP/w2" CLAUDECODE=1 /bin/bash "$TMP/w1/gh" issue list 2>&1 </dev/null) || rc=$?
check "no real gh: exit 127" '[ "$rc" = 127 ] && [[ "$err" == *"no real gh on PATH"* ]]'

passes "no arguments" "" gh
passes "pr view" "pr view 5" gh pr view 5
passes "merge as a flag value" "pr comment 5 --body merge" gh pr comment 5 --body merge
passes "merge as the value of an unknown pr flag" "pr --frob merge 5" gh pr --frob merge 5
passes "pr is the value of an unknown root flag" "--frob pr merge 5" gh --frob pr merge 5
passes "help for merge" "pr merge --help" gh pr merge --help
passes "disable auto-merge" "pr merge 5 --disable-auto" gh pr merge 5 --disable-auto
passes "an extension" "frob 5" gh frob 5
passes "an extension whose arguments look like a merge" "frob pr merge 5" gh frob pr merge 5
passes "no command word" "--version" gh --version
check "no command word: the aliases are not read and nothing else is printed" '! logged "alias list" && [ "$err" = "err:--version" ]'
: >"$FAKE_DIR/alias-fails"
passes "a core command never reads the aliases" "issue list" gh issue list
rm -f "$FAKE_DIR/alias-fails"
passes "short help for merge" "pr merge -h" gh pr merge -h

allowed "reviewed, green, pinned" gh pr merge 5 -R o/r --squash $PIN
check "the real gh gets the same merge arguments" 'logged "pr merge 5 -R o/r --squash $PIN"'
check "the view names the same PR and repo" 'grep -q "^pr view -R o/r --json .* -- 5$" "$FAKE_LOG"'
allowed "flags before merge" gh pr -R o/r merge 5 $PIN
allowed "--flag=value and a bool with a value" gh pr --squash=true merge "--match-head-commit=$SHA" 5 --delete-branch=false
allowed "a short cluster ending in a value" gh pr merge -sdRo/q 5 -t subject -bbody $PIN
check "-Ro/q reaches the view" 'grep -q "^pr view -R o/q " "$FAKE_LOG"'
allowed "a short flag with =" gh pr merge -R=o/p 5 $PIN
check "-R=o/p reaches the view" 'grep -q "^pr view -R o/p " "$FAKE_LOG"'
allowed "the PR after --" gh pr merge $PIN -- 5
allowed "help switched off again" gh pr merge 5 --help --help=false $PIN
allowed "every other merge flag" gh pr merge 5 --merge --rebase -mr -A a@example.com -F f --author-email b@example.com --body b --body-file f --subject s --repo o/x $PIN
check "--repo reaches the view" 'grep -q "^pr view -R o/x " "$FAKE_LOG"'
view '[{"name":"bug"},{"name":"Reviewed"}]' "[$(run_ok a NEUTRAL 1),$(run_ok b SKIPPED 1),{\"context\":\"ci/status\",\"state\":\"SUCCESS\",\"startedAt\":\"2026-01-01T00:00:00Z\"}]"
allowed "label in another case, neutral, skipped and a status context" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),$(run_ok test SUCCESS 2)]"
allowed "a later green run replaces a red one" gh pr merge 5 $PIN

view "$REV" "$GREEN"
refused "--admin" "--admin" gh pr merge 5 --admin $PIN
refused "--admin=false" "--admin" gh pr merge 5 --admin=false $PIN
refused "--auto" "--auto" gh pr merge 5 --auto $PIN
refused "no PR named" "exactly one pull request" gh pr merge $PIN
refused "two PRs" "exactly one pull request" gh pr merge 5 6 $PIN
refused "a flag after -- is a second PR" "exactly one pull request" gh pr merge 5 $PIN -- --squash
refused "no pin" "exactly once" gh pr merge 5 --squash
refused "pin given twice" "exactly once" gh pr merge 5 $PIN $PIN
refused "pin is not the head" "not the live head" gh pr merge 5 --match-head-commit "$OTHER"
refused "unknown long flag" "unknown flag --force" gh pr merge 5 --force $PIN
refused "unknown short flag" "unknown flag -x" gh pr merge 5 -sx $PIN
refused "a flag with no value" "needs a value" gh pr merge 5 --match-head-commit
refused "a short flag with no value" "needs a value" gh pr merge 5 $PIN -R
refused "a short bool flag with a value" "unknown flag -=" gh pr merge 5 -s=true $PIN
printf 'not json' >"$FAKE_DIR/view"
refused "the PR answer is not JSON" "cannot parse" gh pr merge 5 $PIN
view '[{"name":"bug"}]' "$GREEN"
refused "no REVIEWED label" "REVIEWED" gh pr merge 5 $PIN
view "$REV" '[]'
refused "no checks" "no checks" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),$(run_ok lint FAILURE 1)]"
refused "a failed check" "lint (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"slow\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"\",\"startedAt\":\"2026-01-01T00:00:00Z\"}]"
refused "a pending check" "slow (pending)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"rerun\",\"status\":\"QUEUED\",\"conclusion\":\"SUCCESS\",\"startedAt\":\"2026-01-01T00:00:00Z\"}]"
refused "a queued check with an old conclusion" "rerun (pending)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"context\":\"ci/status\",\"state\":\"FAILURE\",\"startedAt\":\"2026-01-01T00:00:00Z\"}]"
refused "a failed status context" "ci/status" gh pr merge 5 $PIN
view "$REV" "[{\"name\":\"test\",\"workflowName\":\"release\",\"status\":\"COMPLETED\",\"conclusion\":\"FAILURE\",\"startedAt\":\"2026-01-01T00:00:00Z\"},{\"name\":\"test\",\"workflowName\":\"ci\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\",\"startedAt\":\"2026-01-02T00:00:00Z\"}]"
refused "a red check is not hidden by a green one of the same name in another workflow" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"test\",\"status\":\"QUEUED\",\"conclusion\":null,\"startedAt\":null}]"
refused "a requeued run with no start time is not hidden by its older green run" "test (pending)" gh pr merge 5 $PIN
view "$REV" "$GREEN"
refused "--disable-auto=false is a merge" "exactly once" gh pr merge 5 --squash --disable-auto=false
view "$REV" "$GREEN" not-a-sha
refused "no usable head" "head" gh pr merge 5 --match-head-commit not-a-sha
view "$REV" "$GREEN"
: >"$FAKE_DIR/view-fails"
refused "the PR cannot be read" "cannot read" gh pr merge 5 $PIN
rm -f "$FAKE_DIR/view-fails"
rc=0
err=$(PATH="$TMP/w1:$TMP/real" CLAUDECODE=1 /bin/bash "$TMP/w1/gh" pr merge 5 $PIN 2>&1 </dev/null) || rc=$?
check "refused: jq missing" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"jq"* ]]'

echo less >"$HOME/.claude/autonomy-level"
refused "dial less" "autonomy level is less" gh pr merge 5 $PIN
check "dial less: the PR is not read" '! grep -q "pr view" "$FAKE_LOG"'
refused "dial less: API merge" "autonomy level is less" gh api -X PUT repos/o/r/pulls/5/merge
passes "dial less: other commands" "pr view 5" gh pr view 5
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$HOME/.claude/autonomy-level"
  refused "dial unreadable" "cannot read" gh pr merge 5 $PIN
  chmod 600 "$HOME/.claude/autonomy-level"
fi
echo full >"$HOME/.claude/autonomy-level"
allowed "dial full" gh pr merge 5 $PIN

view '[]' "$GREEN"
printf 'co: pr checkout\nmm: pr merge\nm2: mm\nloop: loop\nam: api -X PUT repos/o/r/pulls/5/merge\nblock: |-\n    pr\n    "merge"\nshmerge: '"'"'!gh pr merge "$@"'"'"'\nv: pr view\n' >"$FAKE_DIR/aliases"
refused "sh -c" "REVIEWED" sh -c 'gh pr merge 5 --match-head-commit '"$SHA"
WANT_RC=123 refused "xargs" "" sh -c 'echo pr merge 5 | xargs gh'
WANT_RC=123 refused "xargs env" "" sh -c 'echo pr merge 5 | xargs env gh'
refused "env and quotes" "" sh -c 'env gh pr "merge" 5'
refused "a pipe into a shell" "" sh -c 'echo fh pr merge 5 | tr f g | sh'
refused "command and a variable" "" bash -c 'm=mer; command gh pr ${m}ge 5'
refused "flags before merge" "" gh pr -R o/r merge 5
refused "merge after --" "" gh pr -- merge 5
refused "a short cluster before merge" "" gh pr -sd merge 5
refused "a flag with = before merge" "" gh pr --squash=true merge 5
refused "an empty argument before pr" "" gh "" pr merge 5
refused "help switched off again" "REVIEWED" gh pr merge 5 --help --help=false $PIN
refused "a gh shell alias" "" gh shmerge 5
check "the shell alias itself ran, after one alias lookup" 'logged "shmerge 5" && [ "$(grep -cx "alias list" "$FAKE_LOG")" = 1 ]'
refused "an alias for pr merge" "alias mm" gh mm 5 $PIN
refused "an alias of an alias" "alias m2" gh m2 5 $PIN
refused "an alias that never ends" "alias loop" gh loop
refused "a block-style alias with quotes" "alias block" gh block 5
refused "an alias for an API merge" "alias am" gh am
passes "an alias that does not merge" "v 5" gh v 5
passes "the default co alias" "co 5" gh co 5
: >"$FAKE_DIR/alias-fails"
refused "aliases cannot be read" "aliases" gh mm 5
rm -f "$FAKE_DIR/alias-fails"

Q='mutation{mergePullRequest(input:{pullRequestId:"x"}){clientMutationId}}'
refused "REST merge, -X PUT" "gh pr merge <number>" gh api -X PUT repos/o/r/pulls/5/merge
refused "REST merge, --method=PUT" "" gh api repos/o/r/pulls/5/merge --method=PUT
refused "REST merge, clustered -iXPUT" "" gh api -iXPUT /repos/o/r/pulls/5/merge
refused "REST merge, a field" "" gh api repos/o/r/pulls/5/merge -f merge_method=squash
refused "REST merge, percent-encoded" "" gh api -X PUT 'repos/o/r/pulls/5/%6Derge'
refused "REST merge, full URL and query" "" gh api -X PUT 'https://api.github.com/repos/o/r/pulls/5/merge?x=1'
refused "REST merge, other letter case" "" gh api -X PUT repos/o/r/Pulls/5/Merge
printf '{}' >"$TMP/empty.json"
for flag in "-F a=b" "--field a=b" "--raw-field a=b" "--input $TMP/empty.json" "-X=PUT"; do
  refused "REST merge, write flag $flag" "" gh api repos/o/r/pulls/5/merge $flag
done
refused "REST branch merge" "" gh api repos/o/r/merges -f base=main -f head=x
refused "GraphQL merge" "" gh api graphql -f "query=$Q"
refused "GraphQL enqueue" "" gh api graphql -f 'query=mutation{enqueuePullRequest(input:{pullRequestId:"x"}){clientMutationId}}'
refused "GraphQL auto-merge" "" gh api graphql -F 'query=mutation{enablePullRequestAutoMerge(input:{pullRequestId:"x"}){clientMutationId}}'
refused "GraphQL through the REST path" "" gh api /graphql -f "query=$Q"
printf '%s' "$Q" >"$TMP/q.graphql"
refused "GraphQL from a field file" "" gh api graphql -F "query=@$TMP/q.graphql"
printf '{"query":"mutation{mergePullR\\u0065quest(input:{}){clientMutationId}}"}' >"$TMP/body.json"
refused "GraphQL from an --input file, name escaped" "" gh api graphql --input "$TMP/body.json"
refused "GraphQL from --input=file" "" gh api graphql "--input=$TMP/body.json"
mkfifo "$TMP/fifo"
refused "a body that is not a regular file" "regular file" gh api graphql --input "$TMP/fifo"
rc=0
err=$(PATH="$WP" CLAUDECODE=1 gh api graphql --input /dev/stdin <"$TMP/q.graphql" 2>&1 >/dev/null) || rc=$?
check "refused: a body read through a device path" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"regular file"* ]]'
rc=0
err=$(PATH="$TMP/w1:$TMP/real" CLAUDECODE=1 /bin/bash "$TMP/w1/gh" api graphql --input "$TMP/body.json" 2>&1 </dev/null) || rc=$?
check "refused: jq missing for a request body" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"jq"* ]]'
mkdir "$TMP/t"
: >"$FAKE_LOG"
rc=0
err=$(PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" gh api graphql --input - <"$TMP/body.json" 2>&1 >/dev/null) || rc=$?
check "refused: GraphQL merge on stdin" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"* ]] && [ ! -s "$FAKE_LOG" ]'
rc=0
out=$(printf '{"query":"query{viewer{login}}"}' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" FAKE_READ=1 FAKE_RC=3 gh api graphql --input - 2>/dev/null) || rc=$?
check "a harmless stdin body is replayed and the exit code kept" '[ "$rc" = 3 ] && [[ "$out" == *"stdin={\"query\":\"query{viewer{login}}\"}"* ]]'
out=$(printf 'hello' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" FAKE_READ=1 gh api x --input - -F y=@- 2>/dev/null)
check "stdin named twice is read once" '[[ "$out" == *"stdin=hello"* ]]'
check "no copy of stdin is left behind" '[ -z "$(ls -A "$TMP/t")" ]'
: >"$FAKE_LOG"
rc=0
err=$(printf '{}' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/absent" gh api x --input - 2>&1 >/dev/null) || rc=$?
check "refused: stdin cannot be copied" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"copy of stdin"* ]] && [ ! -s "$FAKE_LOG" ]'
passes "REST merge status read" "api repos/o/r/pulls/5/merge" gh api repos/o/r/pulls/5/merge
passes "REST read with a jq filter" "api repos/o/r/pulls/5/merge -q .x" gh api repos/o/r/pulls/5/merge -q .x
passes "another PR write" "api -X PATCH repos/o/r/pulls/5 -f title=x" gh api -X PATCH repos/o/r/pulls/5 -f title=x
passes "merge route inside a field value" "api repos/o/r/issues/5/comments -f body=see pulls/5/merge" gh api repos/o/r/issues/5/comments -f 'body=see pulls/5/merge'
passes "a GraphQL query" "api graphql -f query=query{viewer{login}}" gh api graphql -f 'query=query{viewer{login}}'
passes "a missing body file is left to gh" "api graphql --input $TMP/absent" gh api graphql --input "$TMP/absent"

routing() { view "$REV" "[$(run_ok test SUCCESS 1),$(run_ok 'claude-review / review' FAILURE 1 "${1:-9}")${2:-}]"; }
printf '[{"annotation_level":"failure","message":"not auto-approved, labelled needs-human: t2, size"},{"annotation_level":"failure","message":"Process completed with exit code 1."},{"annotation_level":"warning","message":"important"}]' >"$FAKE_DIR/ann"
printf '[{"context":"independent-review","state":"success","creator":{"type":"User"}}]' >"$FAKE_DIR/statuses"
routing
allowed "routing-only review red with an independent review" gh pr merge 5 -R o/r $PIN
check "the annotations of the job and the statuses of the head are read" 'logged "api --paginate repos/o/r/check-runs/9/annotations" && logged "api --paginate repos/o/r/commits/$SHA/statuses"'
printf '[{"context":"independent-review","state":"success","creator":{"type":"Bot"}}]' >"$FAKE_DIR/statuses"
refused "routing red, review status from a bot" "independent-review" gh pr merge 5 $PIN
printf '[{"context":"independent-review","state":"failure","creator":{"type":"User"}},{"context":"ci","state":"success","creator":{"type":"User"}}]' >"$FAKE_DIR/statuses"
refused "routing red, review status failed and another status green" "independent-review" gh pr merge 5 $PIN
printf '[{"context":"independent-review","state":"success","creator":{"type":"User"}}]' >"$FAKE_DIR/statuses"
routing 9 ",$(run_ok lint FAILURE 1)"
refused "routing red beside another red" "lint (failure)" gh pr merge 5 $PIN
routing x
refused "routing red with no job id" "claude-review / review (failure)" gh pr merge 5 $PIN
routing
: >"$FAKE_DIR/ann-fails"
refused "annotations cannot be read" "annotations" gh pr merge 5 $PIN
rm -f "$FAKE_DIR/ann-fails"
printf '[{"annotation_level":"failure","message":"not auto-approved, labelled needs-human: t2, important"}]' >"$FAKE_DIR/ann"
refused "review red with an important finding" "claude-review" gh pr merge 5 $PIN
printf '[{"annotation_level":"failure","message":"Process completed with exit code 1."}]' >"$FAKE_DIR/ann"
refused "review red with no routing message" "claude-review" gh pr merge 5 $PIN
printf '[{"annotation_level":"failure","message":"not auto-approved, labelled needs-human: t2"}]' >"$FAKE_DIR/ann"
: >"$FAKE_DIR/statuses-fails"
refused "statuses cannot be read" "statuses" gh pr merge 5 $PIN
rm -f "$FAKE_DIR/statuses-fails"
view "$REV" "[$(run_ok test SUCCESS 1),$(run_ok 'claude-review / review' CANCELLED 1 9)]"
refused "a cancelled review is not a routing red" "claude-review / review (cancelled)" gh pr merge 5 $PIN
same_line() { [ -n "$(grep -m1 -F -- "$1" "$LAND")" ] && [ "$(grep -m1 -F -- "$1" "$LAND" | sed 's/^[[:space:]]*//')" = "$(grep -m1 -F -- "$1" "$WRAP" | sed 's/^[[:space:]]*//')" ]; }
check "routing codes match land.sh" 'same_line "ROUTING_CODES="'
check "routing filter matches land.sh" 'same_line "| any(\$m[]; test(" && same_line "and all(\$m[]; . =="'

view "$REV" "$GREEN"
timing=$(PATH="$WP" CLAUDECODE=1 python3 - "$TMP/real/gh" <<'PY'
import statistics, subprocess, sys, time
def median_ms(cmd):
    runs = []
    for _ in range(25):
        start = time.perf_counter()
        subprocess.run(cmd + ["issue", "list"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        runs.append((time.perf_counter() - start) * 1000)
    return statistics.median(runs)
direct, wrapped = median_ms([sys.argv[1]]), median_ms(["gh"])
print("%.1f %.1f %.1f" % (direct, wrapped, wrapped - direct))
PY
)
read -r direct wrapped extra <<<"$timing"
echo "overhead: direct ${direct} ms, through the wrapper ${wrapped} ms, +${extra} ms per call (median of 25 runs)"
check "the wrapper adds under 100 ms to a pass-through call" '[ -n "$extra" ] && [ "${extra%.*}" -lt 100 ]'

[ "$fail" = 0 ] && echo "all action_guard_gh tests passed"
exit "$fail"
