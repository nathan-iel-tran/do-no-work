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
has_word() { case " $ARGS " in *" $1 "*) return 0 ;; esac; return 1; }
ARGS=$*
if has_word pr && has_word merge && [ "${2:-}" != comment ]; then echo MERGED >>"$FAKE_LOG"; exit 0; fi
case "${1:-} ${2:-}" in
  "pr view")
    [ ! -e "$FAKE_DIR/view-fails" ] || { echo "no pull requests found" >&2; exit 1; }
    [ ! -e "$FAKE_DIR/view-noisy" ] || echo "debug noise" >&2
    cat "$FAKE_DIR/view" ;;
  "alias list") [ ! -e "$FAKE_DIR/alias-fails" ] || exit 1; cat "$FAKE_DIR/aliases" ;;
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
run_ok() { printf '{"name":"%s","status":"COMPLETED","conclusion":"%s","detailsUrl":"https://github.com/o/r/actions/runs/%s/job/%s"}' "$1" "$2" "$3" "${4:-2}"; }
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
  check "refused: $name" '[ "$rc" = 1 ] && ! merged && [[ "$err" == *"gh guard: refused:"*"$why"* ]]'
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
passes "merge as a flag value" "pr comment 5 --body merge" gh pr comment 5 --body merge
passes "one flag and nothing else" "--version" gh --version
check "one flag: the aliases are not read and nothing else is printed" '! logged "alias list" && [ "$err" = "err:--version" ]'
passes "pr with nothing after it" "pr" gh pr
: >"$FAKE_DIR/alias-fails"
for pair in "pr create" "pr edit" "pr view" "pr list" "pr checks" "pr diff" "pr comment" "issue view" "issue edit" "issue create" "issue list" "issue comment" \
  "repo view" "repo list" "repo clone" "run view" "run list" "label create" "label list" "search repos" "search prs" "search issues" "search code" \
  "secret set" "secret list" "release create" "auth git-credential"; do
  passes "gh $pair, as this repo's scripts and skills run it, without reading the aliases" "$pair x --json y" gh $pair x --json y
done
passes "a known command with a merge-shaped tail" "pr view --help merge" gh pr view --help merge
refused "two listed names glued into one argument are not a listed command" "aliases" gh "pr checkout|pr" checks
rm -f "$FAKE_DIR/alias-fails"
passes "an extension" "frob 5" gh frob 5
check "an unknown command reads the aliases once" '[ "$(grep -cx "alias list" "$FAKE_LOG")" = 1 ]'
passes "an extension whose arguments look like a merge" "frob pr merge 5" gh frob pr merge 5
passes "a pr subcommand outside the list" "pr revert 5" gh pr revert 5
passes "a command with no subcommand and a flag" "status --org x" gh status --org x

allowed "reviewed, green, pinned" gh pr merge 5 -R o/r --squash $PIN
check "the real gh gets the same merge arguments" 'logged "pr merge 5 -R o/r --squash $PIN"'
check "the view names the same PR and repo" 'grep -q "^pr view 5 -R o/r --json " "$FAKE_LOG"'
allowed "the other accepted flags, in another order" gh pr merge $PIN --repo o/x --merge --rebase --delete-branch 5
check "--repo reaches the view" 'grep -q "^pr view 5 -R o/x --json " "$FAKE_LOG"'
allowed "no repo named" gh pr merge 5 $PIN
check "with no repo the view names none" 'grep -q "^pr view 5 --json " "$FAKE_LOG"'
: >"$FAKE_DIR/view-noisy"
allowed "gh writes to stderr while the PR is read" gh pr merge 5 $PIN
check "that stderr text is shown, not parsed" '[[ "$err" == *"debug noise"* ]]'
rm -f "$FAKE_DIR/view-noisy"
view '[{"name":"bug"},{"name":"Reviewed"}]' "[$(run_ok a NEUTRAL 1),$(run_ok b SKIPPED 1),{\"context\":\"ci/status\",\"state\":\"SUCCESS\"}]"
allowed "label in another case, neutral, skipped and a status context" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),$(run_ok test SUCCESS 2)]"
allowed "a later green run replaces a red one" gh pr merge 5 $PIN

view "$REV" "$GREEN"
for arg in --admin --admin=false --auto --disable-auto --help -h -s --force -- 6 "--match-head-commit=$SHA" -Ro/r --body=x ""; do
  refused "a reviewed, green merge with the extra argument '$arg'" "is not accepted" gh pr merge 5 $PIN "$arg"
done
for pr in 05 0 main https://github.com/o/r/pull/5; do
  refused "a reviewed, green pull request named as '$pr'" "is not accepted" gh pr merge "$pr" $PIN
done
refused "no PR named" "name one pull request" gh pr merge $PIN
refused "no pin" "--match-head-commit once" gh pr merge 5 --squash
refused "pin given twice" "--match-head-commit once" gh pr merge 5 $PIN $PIN
refused "pin is not the head" "not the live head" gh pr merge 5 --match-head-commit "$OTHER"
refused "a pin with no value" "needs a value" gh pr merge 5 --match-head-commit
refused "a repo with no value" "needs a value" gh pr merge 5 $PIN -R
refused "a repo flag followed by a flag" "-R needs a value" gh pr merge 5 $PIN -R --squash
refused "an empty repo" "--repo needs a value" gh pr merge 5 $PIN --repo ""
printf 'not json' >"$FAKE_DIR/view"
refused "the PR answer is not JSON" "cannot parse" gh pr merge 5 $PIN
view '[{"name":"bug"}]' "$GREEN"
refused "no REVIEWED label" "REVIEWED" gh pr merge 5 $PIN
view "$REV" '[]'
refused "no checks" "no checks" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),$(run_ok lint FAILURE 1)]"
refused "a failed check" "lint (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),$(run_ok test SKIPPED 2)]"
refused "a later skipped run does not hide a red one" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),$(run_ok test NEUTRAL 2)]"
refused "a later neutral run does not hide a red one" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),$(run_ok test FAILURE 2)]"
refused "an earlier green run does not hide a red one" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 2),$(run_ok test SUCCESS 2)]"
refused "a green run of the same run id does not hide a red one" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),{\"name\":\"test\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"SUCCESS\",\"detailsUrl\":\"https://github.com/o/r/actions/runs/2/job/2\"}]"
refused "a later run still going does not hide a red one" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[{\"name\":\"test\",\"status\":\"COMPLETED\",\"conclusion\":\"FAILURE\"},$(run_ok test SUCCESS 2)]"
refused "a red check with no run id is never replaced" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[{\"name\":\"test\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"\",\"detailsUrl\":\"https://github.com/o/r/actions/runs/1/job/2\"},$(run_ok test SUCCESS 2)]"
refused "a run still going is not excused by a newer green run" "test (pending)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"context\":\"ci/status\",\"state\":\"FAILURE\"}]"
refused "a failed status context" "ci/status (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"slow\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"\"}]"
refused "a pending check" "slow (pending)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"rerun\",\"status\":\"QUEUED\",\"conclusion\":\"SUCCESS\"}]"
refused "a queued check with an old conclusion" "rerun (pending)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"context\":\"ci/status\",\"state\":\"PENDING\"}]"
refused "a pending status context" "ci/status (pending)" gh pr merge 5 $PIN
view "$REV" "[{\"name\":\"test\",\"workflowName\":\"release\",\"status\":\"COMPLETED\",\"conclusion\":\"FAILURE\",\"detailsUrl\":\"https://github.com/o/r/actions/runs/1/job/2\"},{\"name\":\"test\",\"workflowName\":\"ci\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\",\"detailsUrl\":\"https://github.com/o/r/actions/runs/2/job/2\"}]"
refused "a red check is not hidden by a green one of the same name in another workflow" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test FAILURE 1),$(run_ok other SUCCESS 2)]"
refused "a red check is not hidden by a later green one of another name" "test (failure)" gh pr merge 5 $PIN
view "$REV" "[$(run_ok test SUCCESS 1),{\"name\":\"test\",\"status\":\"QUEUED\",\"conclusion\":null}]"
refused "a requeued run is not hidden by its older green run" "test (pending)" gh pr merge 5 $PIN
view "$REV" "$GREEN" not-a-sha
refused "no usable head" "head" gh pr merge 5 --match-head-commit not-a-sha
view "$REV" "$GREEN"
: >"$FAKE_DIR/view-fails"
refused "the PR cannot be read" "cannot read pull request 5" gh pr merge 5 $PIN
check "gh's own error is shown too" '[[ "$err" == *"no pull requests found"* ]]'
rm -f "$FAKE_DIR/view-fails"
rc=0
err=$(PATH="$TMP/w1:$TMP/real" CLAUDECODE=1 /bin/bash "$TMP/w1/gh" pr merge 5 $PIN 2>&1 </dev/null) || rc=$?
check "refused: jq missing" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"jq"* ]]'

echo less >"$HOME/.claude/autonomy-level"
refused "dial less" "autonomy level is less" gh pr merge 5 $PIN
check "dial less: the PR is not read" '! grep -q "pr view" "$FAKE_LOG"'
passes "dial less: other commands" "pr view 5" gh pr view 5
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$HOME/.claude/autonomy-level"
  refused "dial unreadable" "cannot read" gh pr merge 5 $PIN
  chmod 600 "$HOME/.claude/autonomy-level"
fi
echo full >"$HOME/.claude/autonomy-level"
allowed "dial full" gh pr merge 5 $PIN

view '[]' "$GREEN"
refused "sh -c" "REVIEWED" sh -c 'gh pr merge 5 --match-head-commit '"$SHA"
refused "xargs" "" sh -c 'echo pr merge 5 | xargs gh || exit 1'
refused "xargs env" "" sh -c 'echo pr merge 5 | xargs env gh || exit 1'
refused "env and quotes" "" sh -c 'env gh pr "merge" 5'
refused "a pipe into a shell" "" sh -c 'echo fh pr merge 5 | tr f g | sh'
refused "command and a variable" "" bash -c 'm=mer; command gh pr ${m}ge 5'
view "$REV" "$GREEN"
refused "a flag with a value between pr and merge" "right after pr" gh pr -R o/r merge 5 $PIN
refused "-- between pr and merge" "right after pr" gh pr -- merge 5 $PIN
refused "a flag with = between pr and merge" "right after pr" gh pr --squash=true merge 5 $PIN
refused "help between pr and merge, switched off later" "right after pr" gh pr --help merge 5 $PIN --help=false
refused "an empty argument between pr and merge" "right after pr" gh pr "" merge 5 $PIN
refused "pr with only a flag and a value" "right after pr" gh pr --help x
refused "help before pr merge, switched off later" "gh command first" gh --help pr merge 5 $PIN --admin --help=false
refused "an empty argument before pr" "gh command first" gh "" pr merge 5 $PIN
refused "a flag before a harmless command" "gh command first" gh --help issue list

printf '%s\n' 'co: pr checkout' 'mm: pr merge' 'm2: mm' 'am: api -X PUT repos/o/r/pulls/$1/merge' 'p: pr $1' 'pr ship: pr merge' 'issue ship: pr merge' \
  'block: |-' '    pr' '    "merge"' "sh: '!gh pr merge \"\$@\"'" 'v: pr view' 'vd: pr view $1' 's: status' '"quoted": '"'pr merge'" >"$FAKE_DIR/aliases"
refused "an alias for pr merge" "alias 'mm'" gh mm 5 $PIN
refused "an alias of an alias" "alias 'm2'" gh m2 5 $PIN
refused "an alias for an API merge with a placeholder" "alias 'am'" gh am 5
refused "an alias whose placeholder becomes the subcommand" "alias 'p'" gh p merge 5 $PIN
refused "an alias under pr" "alias 'pr ship'" gh pr ship 5 $PIN
refused "another pr subcommand while an alias under pr could merge" "alias 'pr ship'" gh pr revert 5
refused "an alias under another command" "alias 'issue ship'" gh issue ship 5 $PIN
refused "that alias with a flag before its name" "alias 'issue ship'" gh issue --help ship 5 $PIN
refused "a block-style alias" "alias 'block'" gh block 5
refused "a gh shell alias" "alias 'sh'" gh sh 5 $PIN
refused "an alias with a placeholder after a harmless command" "alias 'vd'" gh vd 5
refused "an alias for a command with no subcommand" "alias 's'" gh s
refused "an alias with a quoted name and expansion" "alias 'quoted'" gh quoted 5
passes "an alias for a listed command, beside block lines" "v 5" gh v 5
passes "the default co alias" "co 5" gh co 5
passes "a listed command while unsafe aliases exist" "pr view 5" gh pr view 5
printf '%s\n' 'issue mine: issue list --mention @me' >"$FAKE_DIR/aliases"
passes "an alias under a command, for a listed command" "issue mine" gh issue mine
printf '%s\n' 'v: pr view' "'pr  ship': pr merge" >"$FAKE_DIR/aliases"
refused "an alias name that cannot be read safely stops every unlisted command" "cannot be read safely" gh frob
refused "that alias itself" "cannot be read safely" gh pr ship 5 $PIN
printf '%s\n' 'v: pr view' 'orphan' >"$FAKE_DIR/aliases"
refused "an alias line with no expansion" "cannot be read safely" gh frob
: >"$FAKE_DIR/aliases"
: >"$FAKE_DIR/alias-fails"
refused "aliases cannot be read" "aliases" gh frob 5
rm -f "$FAKE_DIR/alias-fails"

Q='mutation{mergePullRequest(input:{pullRequestId:"x"}){clientMutationId}}'
refused "REST merge, -X PUT" "gh pr merge <number>" gh api -X PUT repos/o/r/pulls/5/merge
refused "REST merge, --method=PUT" "" gh api repos/o/r/pulls/5/merge --method=PUT
refused "REST merge, clustered -iXPUT" "" gh api -iXPUT /repos/o/r/pulls/5/merge
refused "REST merge, a field" "" gh api repos/o/r/pulls/5/merge -f merge_method=squash
refused "REST merge, percent-encoded" "" gh api -X PUT 'repos/o/r/pulls/5/%6Derge'
refused "REST merge, full URL and query" "" gh api -X PUT 'https://api.github.com/repos/o/r/pulls/5/merge?x=1'
refused "REST merge, other letter case" "" gh api -X PUT repos/o/r/Pulls/5/Merge
refused "REST merge, a dot segment" "" gh api -X PUT repos/o/r/pulls/5/./merge
refused "REST merge, the path taken as another flag's value by the wrapper only" "" gh api -H --input repos/o/r/pulls/5/merge -X PUT
printf '{}' >"$TMP/empty.json"
for flag in "-F a=b" "--field a=b" "--raw-field a=b" "--input $TMP/empty.json" "-X=PUT" "-if a=b" "-iF a=b"; do
  refused "REST merge, write flag $flag" "" gh api repos/o/r/pulls/5/merge $flag
done
refused "REST branch merge" "" gh api repos/o/r/merges -f base=main -f head=x
refused "REST branch merge, trailing slash and full URL" "" gh api -X POST https://api.github.com/repos/o/r/merges/ -f base=main
refused "REST branch merge, the repository named by id" "" gh api -X POST repositories/123/merges -f base=main
refused "REST branch merge, a dot segment" "" gh api -X POST repos/o/r/./merges -f base=main
refused "a write whose path has a parent segment" "" gh api -X POST repos/o/r/x/../merges
refused "GraphQL merge" "" gh api graphql -f "query=$Q"
refused "GraphQL enqueue" "" gh api graphql -f 'query=mutation{enqueuePullRequest(input:{pullRequestId:"x"}){clientMutationId}}'
refused "GraphQL auto-merge" "" gh api graphql -F 'query=mutation{enablePullRequestAutoMerge(input:{pullRequestId:"x"}){clientMutationId}}'
refused "GraphQL branch merge" "" gh api graphql -f 'query=mutation{mergeBranch(input:{repositoryId:"R",base:"main",head:"x"}){clientMutationId}}'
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
check "refused: GraphQL merge on stdin, and its copy is removed" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"* ]] && [ ! -s "$FAKE_LOG" ] && [ -z "$(ls -A "$TMP/t")" ]'
rc=0
out=$(printf '{"query":"query{viewer{login}}"}' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" FAKE_READ=1 FAKE_RC=3 gh api graphql --input - 2>/dev/null) || rc=$?
check "a harmless stdin body is replayed and the exit code kept" '[ "$rc" = 3 ] && [[ "$out" == *"stdin={\"query\":\"query{viewer{login}}\"}"* ]]'
out=$(printf 'hello' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" FAKE_READ=1 gh api x --input - -F y=@- 2>/dev/null)
check "stdin named twice is read once" '[[ "$out" == *"stdin=hello"* ]]'
check "no copy of stdin is left behind" '[ -z "$(ls -A "$TMP/t")" ]'
: >"$FAKE_LOG"
rc=0
err=$(printf '{}' | PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/absent" gh api x --input - 2>&1 >/dev/null) || rc=$?
check "refused: no file for the stdin copy" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"file to copy stdin into"* ]] && [ ! -s "$FAKE_LOG" ]'
mkdir "$TMP/nocat"
printf '#!/bin/bash\nexit 1\n' >"$TMP/nocat/cat"
chmod +x "$TMP/nocat/cat"
: >"$FAKE_LOG"
rc=0
err=$(printf '{}' | PATH="$TMP/nocat:$WP" CLAUDECODE=1 TMPDIR="$TMP/t" gh api x --input - 2>&1 >/dev/null) || rc=$?
check "refused: the stdin copy cannot be written, and nothing is sent" '[ "$rc" = 1 ] && [[ "$err" == *"gh guard: refused:"*"copy of stdin is incomplete"* ]] && [ ! -s "$FAKE_LOG" ] && [ -z "$(ls -A "$TMP/t")" ]'
mkfifo "$TMP/hold"
PATH="$WP" CLAUDECODE=1 TMPDIR="$TMP/t" gh api x --input - <"$TMP/hold" >/dev/null 2>&1 &
pid=$!
exec 9>"$TMP/hold"
for _ in $(seq 1 100); do [ -n "$(ls -A "$TMP/t")" ] && break; sleep 0.1; done
check "the copy exists while stdin is still open" '[ -n "$(ls -A "$TMP/t")" ]'
kill -TERM "$pid"
wait "$pid"
exec 9>&-
check "a signal while stdin is copied leaves no copy behind" '[ -z "$(ls -A "$TMP/t")" ]'
printf 'a\0b' >"$TMP/binary"
run gh api uploads/x --input "$TMP/binary"
check "passes: a binary body, with nothing added to stderr" '[ "$rc" = 0 ] && logged "api uploads/x --input $TMP/binary" && [ "$err" = "err:api" ]'
echo '{}' >b.json
passes "a body file named with a relative path" "api repos/o/r/issues --input ./b.json" gh api repos/o/r/issues --input ./b.json
passes "REST merge status read" "api repos/o/r/pulls/5/merge" gh api repos/o/r/pulls/5/merge
passes "REST read with a jq filter" "api repos/o/r/pulls/5/merge -q .x" gh api repos/o/r/pulls/5/merge -q .x
passes "a read of a file under a merges directory" "api repos/o/r/contents/src/merges/foo.py" gh api repos/o/r/contents/src/merges/foo.py
passes "a read of a ref named merges" "api repos/o/r/git/ref/heads/merges/x" gh api repos/o/r/git/ref/heads/merges/x
passes "a read of the branch merge route" "api repos/o/r/merges" gh api repos/o/r/merges
passes "a read whose path has a dot segment" "api repos/o/r/./pulls" gh api repos/o/r/./pulls
passes "a write to a file under a merges directory" "api -X PUT repos/o/r/contents/src/merges/foo.py -f message=x" gh api -X PUT repos/o/r/contents/src/merges/foo.py -f message=x
passes "another PR write, with a jq filter of one dot" "api -X PATCH repos/o/r/pulls/5 -f title=x -q ." gh api -X PATCH repos/o/r/pulls/5 -f title=x -q .
passes "a write to a file named merges" "api -X PUT repos/o/r/contents/docs/merges -f message=x" gh api -X PUT repos/o/r/contents/docs/merges -f message=x
passes "a PR write with a jq filter that names merged" "api -X PATCH repos/o/r/pulls/5 -f title=x -q .merged" gh api -X PATCH repos/o/r/pulls/5 -f title=x -q .merged
passes "a PR write with merge only in its query string" "api -X PATCH repos/o/r/pulls/5?note=merge -f title=x" gh api -X PATCH 'repos/o/r/pulls/5?note=merge' -f title=x
passes "a field value with a slash that names no merge route" "api repos/o/r/issues/5/comments -f body=see docs/a.md" gh api repos/o/r/issues/5/comments -f 'body=see docs/a.md'
passes "a PR write with a field value that names a file about merging" "api -X PATCH repos/o/r/pulls/5 -f body=docs/merge.md" gh api -X PATCH repos/o/r/pulls/5 -f 'body=docs/merge.md'
passes "a field value that is a path under pulls" "api repos/o/r/issues/5/comments -f body=x/pulls/5/files" gh api repos/o/r/issues/5/comments -f 'body=x/pulls/5/files'
passes "a read whose key=value argument names a merge route" "api repos/o/r/pulls/5 -q x=pulls/5/merge" gh api repos/o/r/pulls/5 -q 'x=pulls/5/merge'
refused "a write whose key=value argument names a merge route" "gh pr merge <number>" gh api repos/o/r/issues/5/comments -f 'body=see pulls/5/merge'
refused "a write whose key=value argument has a dot segment" "" gh api -X POST repos/o/r/issues -f 'body=a/../b'
refused "a write whose key=value argument names the branch merge route" "" gh api -X POST repos/o/r/issues -f 'x=repos/o/r/merges'
passes "a GraphQL query" "api graphql -f query=query{viewer{login}}" gh api graphql -f 'query=query{viewer{login}}'
passes "a missing body file is left to gh" "api graphql --input $TMP/absent" gh api graphql --input "$TMP/absent"
echo less >"$HOME/.claude/autonomy-level"
refused "dial less: an API merge is refused like any other" "gh api call" gh api -X PUT repos/o/r/pulls/5/merge
echo full >"$HOME/.claude/autonomy-level"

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
