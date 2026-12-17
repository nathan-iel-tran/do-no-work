#!/bin/bash
# shellcheck disable=SC2016 # check commands and file contents hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
OK_FILE='feature.txt=hello'
pr_comment() { cat "$FAKE/gh/prs/o__app__34.comment.txt" 2>/dev/null || true; }
clog() { cat "$TEAM_STATE_DIR/runs/$KEY.checks.log" 2>/dev/null || true; }
team_json() { fx_remote_file o/app .claude/team.json "$1"; }
cachedir() { printf '%s/cache/%s' "$TEAM_STATE_DIR" "$KEY"; }
phys() { (cd "$1" && pwd -P); }

echo "-- macOS: the checks run under a generated sandbox-exec profile"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
for d in .docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings; do mkdir -p "$T/home/$d"; done
for f in .netrc .git-credentials .npmrc .pypirc; do : >"$T/home/$f"; done
team_json '{"checks":[{"name":"echo","run":"echo inside"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
prof="$(cat "$TMPDIR/sbx.profile")"
check "macos: the run passes" eq "$(rec $KEY '.status')" pr
check "macos: recorded as seatbelt" eq "$(rec $KEY '.checks.sandbox')" seatbelt
check "macos: the check ran through it" has "$(clog)" inside
check "macos: sandbox-exec was given a profile file" has "$(cat "$TMPDIR/sbx.calls")" '-f '
check "macos: everything else is allowed by default" has "$prof" '(allow default)'
check "macos: writes are denied by default" has "$prof" '(deny file-write*)'
check "macos: the worktree is writable" has "$prof" "(subpath \"$(phys "$(wt1)")\")"
check "macos: the scratch home is writable" bash -c 'grep -Eq "subpath \"$1/[^\"/]+/home\"" <<<"$2"' _ "$(phys "$TMPDIR")" "$prof"
check "macos: the run's cache is writable" has "$prof" "(subpath \"$(phys "$(cachedir)")\")"
check "macos: the temporary directory is writable" has "$prof" "(subpath \"$(phys "$TMPDIR")\")"
for d in .docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings; do
  check "macos: ~/$d is denied for reads and writes" has "$prof" "(deny file-read* file-write* (subpath \"$(phys "$T/home/$d")\"))"
done
for f in .netrc .git-credentials .npmrc .pypirc; do
  check "macos: ~/$f is denied for reads and writes" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/home")/$f\"))"
done
check "macos: the denials come after the write allowance, so they win" bash -c 'a="$(grep -n "(allow file-write\*" <<<"$1" | head -1 | cut -d: -f1)"; d="$(grep -n "(deny file-read\*" <<<"$1" | head -1 | cut -d: -f1)"; [ "$a" -lt "$d" ]' _ "$prof"
unset FAKE_COMMIT_FILE

echo "-- macOS: paths that do not exist are not listed"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
mkdir -p "$T/home/.ssh"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
prof="$(cat "$TMPDIR/sbx.profile")"
check "macos: an existing directory is listed" has "$prof" '/.ssh"))'
check "macos: a missing directory is not" lacks "$prof" '/.kube'
check "macos: a missing file is not" lacks "$prof" '/.netrc'
unset FAKE_COMMIT_FILE

echo "-- macOS without a working sandbox-exec fails closed"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
fx_run
check "closed: blocked with no sandbox" has "$(rec $KEY '.reason')" 'no sandbox'
check "closed: the reason names sandbox-exec" has "$(rec $KEY '.reason')" 'sandbox-exec'
check "closed: the PR code never ran" test ! -e "$T/pr-code-ran"
unset FAKE_COMMIT_FILE

echo "-- another OS fails closed too"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
check "linux without bwrap: blocked" has "$(rec $KEY '.reason')" 'no sandbox'
unset FAKE_COMMIT_FILE

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
