#!/bin/bash
# shellcheck disable=SC2016 # check commands, bash -c scripts and file contents hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
PIN='31d67eda2898d85b9c94afdd310cb2d1dc2864f8'
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
pr_comment() { cat "$FAKE/gh/prs/o__app__34.comment.txt" 2>/dev/null || true; }
clog() { cat "$TEAM_STATE_DIR/runs/$KEY.checks.log" 2>/dev/null || true; }
result_of() { rec $KEY ".checks.results[] | select(.name == \"$1\") | .$2"; }
team_json() { fx_team_json "$1"; }
engineer_commits() { export FAKE_COMMIT_FILE="$1"; }
reset_engineer() { unset FAKE_COMMIT_FILE FAKE_DIRTY FAKE_HEAD_OVERRIDE; }
OK_FILE='feature.txt=hello'

echo "-- passing checks are recorded"
fx_new_env
team_json '{"checks":[{"name":"file","run":"test -f feature.txt"},{"name":"echo","run":"echo ran-ok"}]}'
engineer_commits "$OK_FILE"
fx_run
check "all pass: the run ends pr" eq "$(rec $KEY '.status')" pr
check "all pass: the PR url is kept" eq "$(rec $KEY '.pr')" "$FAKE_PR_URL"
check "all pass: checks.status passed" eq "$(rec $KEY '.checks.status')" passed
check "all pass: one result per check and the comment check" eq "$(rec $KEY '[.checks.results[].name] | join(",")')" 'file,echo,comments'
check "all pass: every result passed" eq "$(rec $KEY '[.checks.results[].status] | unique | join(",")')" pass
check "all pass: the head is recorded" eq "$(rec $KEY '.checks.head')" "$(git -C "$(wt1)" rev-parse HEAD)"
check "all pass: the output is kept" has "$(clog)" 'ran-ok'
check "all pass: the log has a header per check" eq "$(clog | grep -c '^== .* (exit 0')" 3
check "all pass: nothing is posted on the PR" eq "$(pr_comment)" ""
check "all pass: no needs-human" lacks "$(labels_of)" needs-human
check "all pass: the issue keeps claimed:eng" has "$(labels_of)" claimed:eng
reset_engineer

echo "-- a failing check"
fx_new_env
team_json '{"checks":[{"name":"good","run":"echo good-output"},{"name":"bad","run":"echo boom-output; echo boom-error >&2; exit 3"}]}'
engineer_commits "$OK_FILE"
fx_run
check "fail: the run is blocked" eq "$(rec $KEY '.status')" blocked
check "fail: the reason names the failing check" eq "$(rec $KEY '.reason')" 'proof gate failed: bad'
check "fail: the PR url is kept on the record" eq "$(rec $KEY '.pr')" "$FAKE_PR_URL"
check "fail: needs-human" has "$(labels_of)" needs-human
check "fail: claimed:eng is gone" lacks "$(labels_of)" claimed:eng
check "fail: checks.status failed" eq "$(rec $KEY '.checks.status')" failed
check "fail: the failing check has its exit code" eq "$(result_of bad exit)" 3
check "fail: the passing check is recorded as passed" eq "$(result_of good status)" pass
check "fail: the PR comment names the failing check" has "$(pr_comment)" '### bad (exit 3)'
check "fail: the PR comment has its stdout" has "$(pr_comment)" 'boom-output'
check "fail: the PR comment has its stderr" has "$(pr_comment)" 'boom-error'
check "fail: the PR comment is headed" has "$(pr_comment)" '## team checks'
check "fail: the PR comment skips the passing check" lacks "$(pr_comment)" 'good-output'
check "fail: one PR comment" eq "$(grep -c '^PR ' "$FAKE/gh/comments.log")" 1
check "fail: the issue comment says blocked with the reason" has "$(comments)" 'proof gate failed: bad'
check "fail: the full log is kept" has "$(clog)" 'boom-output'
check "fail: never recorded as pr" bash -c '! grep -q "\"status\":\"pr\"" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.json"
reset_engineer

echo "-- the comment is bounded"
fx_new_env
team_json '{"checks":[{"name":"noisy","run":"seq 1 500; exit 1"}]}'
engineer_commits "$OK_FILE"
fx_run
body="$(pr_comment)"
check "bounded: the tail is at most 40 lines of output" bash -c '[ "$(grep -cE "^[0-9]+$" <<<"$1")" -le 40 ]' _ "$body"
check "bounded: the end of the output is there" has "$body" '500'
check "bounded: the start is not" bash -c '! grep -qx 1 <<<"$1"' _ "$body"
fx_new_env
team_json '{"checks":[{"name":"wide","run":"head -c 20000 /dev/zero | tr \"\\0\" x; exit 1"}]}'
engineer_commits "$OK_FILE"
fx_run
check "bounded: at most 3000 bytes of output" bash -c '[ "$(wc -c <<<"$1")" -lt 3600 ]' _ "$(pr_comment)"
reset_engineer

echo "-- timeout"
fx_new_env
team_json '{"checks":[{"name":"slow","run":"sleep 30","timeout":1},{"name":"after","run":"echo after-ran"}]}'
engineer_commits "$OK_FILE"
start="$(date +%s)"
fx_run
check "timeout: the gate did not wait for the sleep" bash -c '[ $(( $(date +%s) - $1 )) -lt 25 ]' _ "$start"
check "timeout: the result says timeout" eq "$(result_of slow status)" timeout
check "timeout: the PR comment says so" has "$(pr_comment)" '### slow (timeout'
check "timeout: the next check still ran" eq "$(result_of after status)" pass
check "timeout: the run is blocked" eq "$(rec $KEY '.status')" blocked
reset_engineer

echo "-- the worktree must be the PR head"
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
engineer_commits "$OK_FILE"
export FAKE_HEAD_OVERRIDE=0123456789abcdef0123456789abcdef01234567
fx_run
check "head mismatch: blocked" eq "$(rec $KEY '.status')" blocked
check "head mismatch: the reason names both commits" bash -c 'case "$1" in *0123456789ab*) exit 0 ;; esac; exit 1' _ "$(rec $KEY '.reason')"
check "head mismatch: the reason names the worktree commit" has "$(rec $KEY '.reason')" "$(git -C "$(wt1)" rev-parse --short HEAD)"
check "head mismatch: no check ran" eq "$(clog)" ""
check "head mismatch: the PR says why" has "$(pr_comment)" 'not the PR head'
reset_engineer
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
engineer_commits "$OK_FILE"
export FAKE_DIRTY=1
fx_run
check "dirty tree: blocked" eq "$(rec $KEY '.status')" blocked
check "dirty tree: the reason" has "$(rec $KEY '.reason')" 'uncommitted changes'
check "dirty tree: no check ran" eq "$(clog)" ""
reset_engineer

echo "-- the environment"
fx_new_env
team_json '{"checks":[{"name":"env","run":"test -z \"$CLAUDE_CODE_OAUTH_TOKEN$ANTHROPIC_API_KEY$GH_TOKEN$GITHUB_TOKEN\""},{"name":"home","run":"test -n \"$HOME\""}]}'
engineer_commits "$OK_FILE"
export CLAUDE_CODE_OAUTH_TOKEN=secret-a ANTHROPIC_API_KEY=secret-b GH_TOKEN=secret-c GITHUB_TOKEN=secret-d
fx_run
unset CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY GH_TOKEN GITHUB_TOKEN
check "credentials are stripped from a check" eq "$(result_of env status)" pass
check "other variables are kept" eq "$(result_of home status)" pass
check "the run passed" eq "$(rec $KEY '.status')" pr
reset_engineer

echo "-- a check starts from an empty environment and a scratch home"
fx_new_env
mkdir -p "$T/gomod" "$T/home/.cache"
printf '//registry.npmjs.org/:_authToken=real-token\n' >"$T/home/.npmrc"
team_json '{"env":["MYREPO_FLAG","NOT_SET_ANYWHERE"],"checks":[{"name":"vars","run":"printenv | sort"},{"name":"npmrc","run":"test ! -e \"$HOME/.npmrc\""},{"name":"scratch","run":"test \"$HOME\" != \"'"$T"'/home\""},{"name":"gomod","run":"printenv GOMODCACHE"}]}'
engineer_commits "$OK_FILE"
export AWS_SECRET_ACCESS_KEY=aws-secret AWS_ACCESS_KEY_ID=aws-id NPM_TOKEN=npm-tok SSH_AUTH_SOCK=/tmp/agent.sock GH_TOKEN=gh-tok GITHUB_TOKEN=ghp-tok \
  CLAUDE_CODE_OAUTH_TOKEN=oauth-tok ANTHROPIC_API_KEY=api-key CUSTOM_PLAIN=plain MYREPO_FLAG=on LC_ALL=C GOMODCACHE="$T/gomod"
fx_run
unset GOMODCACHE AWS_SECRET_ACCESS_KEY AWS_ACCESS_KEY_ID NPM_TOKEN SSH_AUTH_SOCK GH_TOKEN GITHUB_TOKEN CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY CUSTOM_PLAIN MYREPO_FLAG LC_ALL
log="$(clog)"
for v in AWS_SECRET_ACCESS_KEY AWS_ACCESS_KEY_ID NPM_TOKEN SSH_AUTH_SOCK GH_TOKEN GITHUB_TOKEN CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY CUSTOM_PLAIN; do
  check "a check never sees $v" lacks "$log" "$v="
done
check "no secret value reaches the log" bash -c '! grep -qE "aws-secret|npm-tok|gh-tok|ghp-tok|oauth-tok|api-key|real-token" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.checks.log"
check "PATH is kept" has "$log" 'PATH='
check "a locale variable is kept" has "$log" 'LC_ALL=C'
check "a variable the repo lists is passed" has "$log" 'MYREPO_FLAG=on'
check "a listed name the dispatcher lacks is not invented" lacks "$log" 'NOT_SET_ANYWHERE'
check "HOME is a scratch directory, not the real home" eq "$(result_of scratch status)" pass
check "the real ~/.npmrc is not visible" eq "$(result_of npmrc status)" pass
check "a cache directory is passed by name, per run, not the owner's" has "$log" "GOMODCACHE=$TEAM_STATE_DIR/cache/$KEY/gomod"
check "the owner's cache directory is not passed" lacks "$log" "$T/gomod"
check "the cache home is per run" has "$log" "XDG_CACHE_HOME=$TEAM_STATE_DIR/cache/$KEY/xdg"
check "the run passed" eq "$(rec $KEY '.status')" pr
reset_engineer

echo "-- a check's output is capped on disk"
fx_new_env
team_json '{"checks":[{"name":"big","run":"head -c 600000 /dev/zero | tr \"\\0\" x; echo THE-END; exit 1"},{"name":"small","run":"echo tiny"}]}'
engineer_commits "$OK_FILE"
fx_run
check "capped: the kept log is bounded" bash -c '[ "$(wc -c <"$1")" -lt 270000 ]' _ "$TEAM_STATE_DIR/runs/$KEY.checks.log"
check "capped: the end of the output is kept" has "$(clog)" 'THE-END'
check "capped: truncation is noted in the log" has "$(clog)" '[output truncated: the first bytes were dropped, the last 262144 bytes are kept]'
check "capped: the result says truncated" eq "$(result_of big truncated)" true
check "capped: a short output is not marked" eq "$(result_of small truncated)" false
check "capped: the failing exit code is still seen" eq "$(result_of big exit)" 1
check "capped: the PR comment stays bounded" bash -c '[ "$(wc -c <"$1")" -lt 3800 ]' _ "$FAKE/gh/prs/o__app__34.comment.txt"
fx_new_env
team_json '{"checks":[{"name":"flood","run":"head -c 80000000 /dev/zero | tr \"\\0\" y"}]}'
engineer_commits "$OK_FILE"
fx_run
check "flood: the run finished and passed the check" eq "$(result_of flood status)" pass
check "flood: the kept log is bounded" bash -c '[ "$(wc -c <"$1")" -lt 270000 ]' _ "$TEAM_STATE_DIR/runs/$KEY.checks.log"
check "flood: marked truncated" eq "$(result_of flood truncated)" true
reset_engineer

echo "-- the repo's pre-commit hooks run again over the PR"
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
engineer_commits "$OK_FILE"
fx_run
base="$(git -C "$(wt1)" merge-base "$(git --git-dir="$FAKE/remotes/o__app.git" rev-parse main)" HEAD)"
check "pre-commit: the hooks were installed first" has "$(cat "$FAKE/precommit.calls")" '|install'
check "pre-commit: run from the merge base to HEAD, in the worktree" has "$(cat "$FAKE/precommit.calls")" "$(cd "$(wt1)" && pwd -P)|run -c $TEAM_STATE_DIR/runs/$KEY.pre-commit-config.yaml --from-ref $base --to-ref HEAD"
check "pre-commit: recorded as a check that passed" eq "$(result_of pre-commit status)" pass
check "pre-commit: the run ends pr" eq "$(rec $KEY '.status')" pr
reset_engineer
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
engineer_commits "$OK_FILE"
: >"$FAKE/precommit_run_fail"
fx_run
check "skipped hook: the gate fails on pre-commit" eq "$(rec $KEY '.reason')" 'proof gate failed: pre-commit'
check "skipped hook: blocked with needs-human" has "$(labels_of)" needs-human
check "skipped hook: the PR comment has the hook output" has "$(pr_comment)" 'Failed - files were modified by this hook'
check "skipped hook: the comment names the check" has "$(pr_comment)" '### pre-commit (exit 1)'
reset_engineer
fx_new_env
engineer_commits "$OK_FILE"
fx_run
check "no pre-commit config: the hooks are not run" test ! -e "$FAKE/precommit.calls"
check "no pre-commit config: no pre-commit result" eq "$(rec $KEY '[.checks.results[].name] | index("pre-commit")')" null

echo "-- bwrap hides the owner's config when it is usable"
fx_new_env
mkdir -p "$T/home/.ssh" "$T/home/.config" "$T/home/.claude" "$T/home/.cache"
engineer_commits "$OK_FILE"
fx_run
check "no usable bwrap: recorded as none" eq "$(rec $KEY '.checks.sandbox')" none
check "no usable bwrap: the checks still ran" eq "$(result_of comments status)" pass
check "no usable bwrap: the reason is logged" has "$(errall)" 'bwrap is not usable'
reset_engineer
fx_new_env
mkdir -p "$T/home/.ssh" "$T/home/.config" "$T/home/.claude" "$T/home/.cache"
team_json '{"checks":[{"name":"echo","run":"echo inside"}]}'
engineer_commits "$OK_FILE"
: >"$TMPDIR/bwrap.on"
fx_run
calls="$(cat "$TMPDIR/bwrap.calls")"
check "bwrap: recorded" eq "$(rec $KEY '.checks.sandbox')" bwrap
check "bwrap: the root is read-only" has "$calls" '--ro-bind / /'
check "bwrap: ~/.ssh is hidden" has "$calls" "--tmpfs $T/home/.ssh"
check "bwrap: ~/.config is hidden" has "$calls" "--tmpfs $T/home/.config"
check "bwrap: ~/.claude is hidden" has "$calls" "--tmpfs $T/home/.claude"
check "bwrap: a directory that does not exist is not listed" lacks "$calls" '.password-store'
check "bwrap: the worktree is writable" has "$calls" "--bind $(wt1) $(wt1)"
check "bwrap: the per-run cache is writable" has "$calls" "--bind $TEAM_STATE_DIR/cache/$KEY $TEAM_STATE_DIR/cache/$KEY"
check "bwrap: the owner's cache is not bound writable" lacks "$calls" "--bind $T/home/.cache"
check "bwrap: the check ran through it" has "$(clog)" 'inside'
check "bwrap: the run passed" eq "$(rec $KEY '.status')" pr
reset_engineer

echo "-- runs once"
fx_new_env
: >"$T/counter"
team_json "{\"checks\":[{\"name\":\"count\",\"run\":\"echo x >> $T/counter\"}]}"
engineer_commits "$OK_FILE"
fx_run
tick
tick
check "each check runs once" eq "$(wc -l <"$T/counter" | tr -d ' ')" 1
reset_engineer

echo "-- no declared checks"
fx_new_env
engineer_commits "$OK_FILE"
fx_run
check "none declared: only the comment check ran" eq "$(rec $KEY '[.checks.results[].name] | join(",")')" comments
check "none declared: the run passes" eq "$(rec $KEY '.status')" pr
check "none declared: the log says so" has "$(errall)" 'no declared checks'
reset_engineer

echo "-- a pr result must be backed by the run's own commit"
fx_new_env
fx_run
check "no commits: blocked, not passed" eq "$(rec $KEY '.status')" blocked
check "no commits: the reason" eq "$(rec $KEY '.reason')" 'proof gate failed: no commit ahead of the default branch'
check "no commits: never recorded as pr" bash -c '! grep -q "\"status\":\"pr\"" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.json"
check "no commits: the record says failed" eq "$(rec $KEY '.checks.status')" failed
check "no commits: needs-human" has "$(labels_of)" needs-human
check "no commits: the PR is told" has "$(pr_comment)" 'no commit ahead of the default branch'
check "no commits: no check ran and nothing was fetched" test ! -e "$FAKE/gh/checker_fetches.log"
fx_new_env
engineer_commits "$OK_FILE"
export FAKE_BRANCH=feat-x
fx_run
check "a branch that matches the PR head ref: passes" eq "$(rec $KEY '.status')" pr
reset_engineer
fx_new_env
engineer_commits "$OK_FILE"
export FAKE_BRANCH=feat-x FAKE_PR_BRANCH=somebody-elses
fx_run
check "a PR from another branch: blocked" eq "$(rec $KEY '.status')" blocked
check "a PR from another branch: both names are in the reason" has "$(rec $KEY '.reason')" 'somebody-elses'
check "a PR from another branch: the worktree branch is named" has "$(rec $KEY '.reason')" 'feat-x'
check "a PR from another branch: no check ran" eq "$(clog)" ""
reset_engineer
fx_new_env
engineer_commits "$OK_FILE"
export FAKE_PR_CROSS=true
fx_run
check "a PR from a fork: blocked" eq "$(rec $KEY '.status')" blocked
check "a PR from a fork: the reason" has "$(rec $KEY '.reason')" 'another repository'
reset_engineer
fx_new_env
engineer_commits "$OK_FILE"
fx_run
check "a detached worktree: only the commit is compared and the run passes" eq "$(rec $KEY '.status')" pr

echo "-- the worktree cannot be compared"
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
engineer_commits "$OK_FILE"
tick --once o/app#1
wait_run "$KEY"
mv "$FAKE/remotes/o__app.git" "$FAKE/remotes/o__app.gone"
tick
check "unreachable remote: blocked, never skipped" eq "$(rec $KEY '.status')" blocked
check "unreachable remote: the reason says what failed" has "$(rec $KEY '.reason')" 'GitHub reports no default branch for o/app'
check "unreachable remote: no check ran" eq "$(clog)" ""
check "unreachable remote: the record says failed" eq "$(rec $KEY '.checks.status')" failed
reset_engineer

echo "-- an engineer that moves the private default ref gains nothing"
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
engineer_commits "$OK_FILE"
export FAKE_ENGINEER_CMD='git update-ref refs/dnw/default HEAD'
fx_run
unset FAKE_ENGINEER_CMD
check "moved default ref: the gate still counts the commit as ahead and runs" eq "$(rec $KEY '.status')" pr
check "moved default ref: the check ran" eq "$(result_of echo status)" pass
reset_engineer

echo "-- a failed PR comment is still a failure"
fx_new_env
team_json '{"checks":[{"name":"bad","run":"exit 1"}]}'
engineer_commits "$OK_FILE"
: >"$FAKE/gh/prcomment_fail"
fx_run
check "comment failure: the run is blocked" eq "$(rec $KEY '.status')" blocked
check "comment failure: needs-human" has "$(labels_of)" needs-human
check "comment failure: the error is logged" has "$(errall)" 'cannot post the checks comment'
reset_engineer

echo "-- the comment check"
fx_new_env
engineer_commits $'scripts/x.sh=#!/bin/bash\n# loop over the files\nfor f in a b; do echo "$f"; done'
fx_run
check "narration: blocked" eq "$(rec $KEY '.status')" blocked
check "narration: the comments check failed" eq "$(result_of comments status)" fail
check "narration: the reason names comments" eq "$(rec $KEY '.reason')" 'proof gate failed: comments'
check "narration: the PR comment quotes the error line" has "$(pr_comment)" '::error file=scripts/x.sh,line=2::'
check "narration: the PR comment names the policy" has "$(pr_comment)" 'Policy: no comments by default'
reset_engineer
fx_new_env
engineer_commits $'scripts/x.sh=#!/bin/bash\n# Copyright 2026 Example Org. Licensed under the MIT License.\n# shellcheck disable=SC2016 jq program uses dollar variables\nprintf \'%s\\n\' \'$x\''
fx_run
check "license header and suppression with a reason: passes" eq "$(result_of comments status)" pass
check "license header and suppression with a reason: the run ends pr" eq "$(rec $KEY '.status')" pr
reset_engineer
fx_new_env
engineer_commits $'scripts/x.sh=#!/bin/bash\n# shellcheck disable=SC2016\nprintf \'%s\\n\' \'$x\''
fx_run
check "suppression with no reason: fails" eq "$(result_of comments status)" fail
reset_engineer
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
engineer_commits $'scripts/x.sh=#!/bin/bash\n# why this works\necho ok'
fx_run
check "a narration comment fails even when every declared check passes" eq "$(rec $KEY '.reason')" 'proof gate failed: comments'
check "the declared check still ran" eq "$(result_of echo status)" pass
reset_engineer

echo "-- the checker is fetched once, at the pin, and cached"
fx_new_env
engineer_commits "$OK_FILE"
fx_run
fetches="$(cat "$FAKE/gh/checker_fetches.log")"
check "fetch: both files" eq "$(printf '%s\n' "$fetches" | wc -l | tr -d ' ')" 2
check "fetch: the pinned commit" eq "$(printf '%s\n' "$fetches" | grep -c "ref=$PIN")" 2
check "fetch: the checker script" has "$fetches" 'scripts/check-comments.sh'
check "fetch: the scanner" has "$fetches" 'scripts/comment-scan.awk'
check "fetch: cached under the state dir" test -s "$TEAM_STATE_DIR/comment-check/$PIN/comment-scan.awk"
fx_issue o/app 2
tick --once o/app#2
wait_run o__app__2
tick
check "fetch: the second run reuses the cache" eq "$(wc -l <"$FAKE/gh/checker_fetches.log" | tr -d ' ')" 2
check "fetch: the second run was gated" eq "$(rec o__app__2 '.checks.status')" passed
reset_engineer
fx_new_env
engineer_commits "$OK_FILE"
: >"$FAKE/gh/checker_fail"
fx_run
check "fetch fails: blocked" eq "$(rec $KEY '.status')" blocked
check "fetch fails: the comments check errored" eq "$(result_of comments status)" error
check "fetch fails: the reason names it" eq "$(rec $KEY '.reason')" 'proof gate failed: comments'
check "fetch fails: the PR comment has the error" has "$(pr_comment)" 'comment check unavailable'
check "fetch fails: the error text is there" has "$(pr_comment)" 'HTTP 502'
reset_engineer

echo "-- the pin matches the workflow"
dispatch_pin="$(sed -n "s/^COMMENT_CHECK_REF='\\([0-9a-f]*\\)'.*/\\1/p" "$REPO/bin/team-dispatch")"
workflow_pin="$(sed -n 's/^ *ref: *\([0-9a-f]\{40\}\).*/\1/p' "$REPO/.github/workflows/comment-check.yml")"
check "dispatcher pin equals the comment-check workflow pin" eq "$dispatch_pin" "$workflow_pin"
check "the pin is a full commit" eq "${#dispatch_pin}" 40

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
