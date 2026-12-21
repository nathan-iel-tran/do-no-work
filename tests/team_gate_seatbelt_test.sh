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
team_json() { fx_team_json "$1"; }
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
writes="$(grep '(allow file-read\* file-write\*' <<<"$prof")"
check "macos: the run passes" eq "$(rec $KEY '.status')" pr
check "macos: recorded as seatbelt" eq "$(rec $KEY '.checks.sandbox')" seatbelt
check "macos: the check ran through it" has "$(clog)" inside
check "macos: sandbox-exec was given a profile file" has "$(cat "$TMPDIR/sbx.calls")" '-f '
check "macos: nothing is allowed by default" has "$prof" '(deny default)'
check "macos: no allow default anywhere" lacks "$prof" '(allow default)'
check "macos: the only mach-lookup is the two trustd services" eq "$(grep 'mach-lookup' <<<"$prof")" '(allow mach-lookup (global-name "com.apple.trustd") (global-name "com.apple.trustd.agent"))'
check "macos: unix sockets are allowed back inside the four writable trees, after the deny and before the hidden-path denials" bash -c 'd="$(grep -n "^(deny network-outbound (remote unix-socket))" <<<"$1" | head -1 | cut -d: -f1)"; h="$(grep -n "^(deny file-read\* file-write\* (subpath \".*/.ssh" <<<"$1" | head -1 | cut -d: -f1)"; n=0; for l in $(grep -n "^(allow network-outbound (remote unix-socket (subpath" <<<"$1" | cut -d: -f1); do [ "$l" -gt "$d" ] && [ "$l" -lt "$h" ] && n=$((n + 1)); done; [ "$n" -eq 4 ]' _ "$prof"
check "macos: each writable tree gets a socket allowance" bash -c 'while read -r l; do grep -qF "(allow network-outbound (remote unix-socket (subpath \"$l\")))" <<<"$2" || exit 1; done <<<"$(sed -n "s/^(allow file-read\* file-write\* (subpath \"\(.*\)\"))$/\1/p" <<<"$1")"' _ "$prof" "$prof"
check "macos: no wildcard or prefix mach service" bash -c '! grep -E "global-name-(prefix|regex)" <<<"$1"' _ "$prof"
check "macos: network is allowed" has "$prof" '(allow network*)'
check "macos: path unix sockets are denied after the network allowance" bash -c 'a="$(grep -n "^(allow network\*)" <<<"$1" | head -1 | cut -d: -f1)"; d="$(grep -n "^(deny network-outbound (remote unix-socket))" <<<"$1" | head -1 | cut -d: -f1)"; [ -n "$a" ] && [ -n "$d" ] && [ "$a" -lt "$d" ]' _ "$prof"
check "macos: no file-ioctl" lacks "$prof" 'ioctl'
check "macos: /dev/tty is never writable" lacks "$prof" '/dev/tty'
for b in launchctl open osascript; do
  check "macos: exec of $b is denied" bash -c 'grep "(deny process-exec\*" <<<"$1" | grep -q "/$2\""' _ "$prof" "$b"
done
check "macos: the worktree is writable" has "$writes" "(subpath \"$(phys "$(wt1)")\")"
check "macos: the scratch home is writable" bash -c 'grep -Eq "subpath \"$1/team-dispatch[^\"/]*/home\"" <<<"$2"' _ "$(phys "$TMPDIR")" "$writes"
check "macos: the per-run temporary directory is writable" bash -c 'grep -Eq "subpath \"$1/team-dispatch[^\"/]*/tmp\"" <<<"$2"' _ "$(phys "$TMPDIR")" "$writes"
check "macos: the run's cache is writable" has "$writes" "(subpath \"$(phys "$(cachedir)")\")"
check "macos: exactly four writable trees" eq "$(grep -c . <<<"$writes")" 4
check "macos: /tmp is not writable" lacks "$prof" '"/private/tmp'
check "macos: /var/tmp is not writable" lacks "$prof" '"/private/var/tmp'
check "macos: the shared temporary directory is not writable" lacks "$writes" "(subpath \"$(phys "$TMPDIR")\")"
check "macos: the dispatcher scratch directory is denied" bash -c 'grep -Eq "^\(deny file-read\* file-write\* \(subpath \"$1/team-dispatch[^\"/]*\"\)\)$" <<<"$2"' _ "$(phys "$TMPDIR")" "$prof"
check "macos: the worktree .git is denied for writes" has "$prof" "(deny file-write* (subpath \"$(phys "$(wt1)")/.git\") (literal \"$(phys "$(wt1)")/.git\"))"
for d in .docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings; do
  check "macos: ~/$d is denied for reads and writes" has "$prof" "(deny file-read* file-write* (subpath \"$(phys "$T/home/$d")\"))"
done
for f in .netrc .git-credentials .npmrc .pypirc; do
  check "macos: ~/$f is denied for reads and writes" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/home")/$f\"))"
done
check "macos: the home and temporary allowances come after the scratch denial" bash -c 'd="$(grep -n "^(deny file-read\* file-write\* (subpath \".*/team-dispatch" <<<"$1" | head -1 | cut -d: -f1)"; a="$(grep -n "/home\"))$" <<<"$1" | head -1 | cut -d: -f1)"; [ "$d" -lt "$a" ]' _ "$prof"
check "macos: the hidden-path denials come last so they win" bash -c 'a="$(grep -n "^(allow file-read\* file-write\*" <<<"$1" | tail -1 | cut -d: -f1)"; d="$(grep -n "^(deny file-read\* file-write\* (subpath \".*/.ssh" <<<"$1" | head -1 | cut -d: -f1)"; [ "$a" -lt "$d" ]' _ "$prof"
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

echo "-- macOS: a hidden file that is a symlink hides its target too"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
mkdir -p "$T/dotfiles" "$T/home/.ssh"
echo secret >"$T/dotfiles/netrc"
ln -s "$T/dotfiles/netrc" "$T/home/.netrc"
echo secret >"$T/dotfiles/npm-real"
ln -s "$T/dotfiles/npm-hop" "$T/home/.npmrc"
ln -s "$T/dotfiles/npm-real" "$T/dotfiles/npm-hop"
echo secret >"$T/dotfiles/pypirc-real"
ln -s ../dotfiles/pypirc-real "$T/home/.pypirc"
mkdir -p "$T/dotfiles/ssh" "$T/dotfiles/gh" "$T/home/.config/gh" "$T/home/.aws"
echo secret >"$T/dotfiles/ssh/id_key"
echo secret >"$T/dotfiles/ssh/my key"
echo secret >"$T/dotfiles/gh/hosts.yml"
echo secret >"$T/dotfiles/aws-credentials"
ln -s "$T/dotfiles/ssh/id_key" "$T/home/.ssh/id_key"
ln -s "../../dotfiles/ssh/my key" "$T/home/.ssh/my key"
ln -s ../../../dotfiles/gh/hosts.yml "$T/home/.config/gh/hosts.yml"
ln -s ../../dotfiles/aws-credentials "$T/home/.aws/credentials"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
prof="$(cat "$TMPDIR/sbx.profile")"
check "symlink: the run passes" eq "$(rec $KEY '.status')" pr
check "symlink: the link path is denied" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/home")/.netrc\"))"
check "symlink: the resolved target is denied" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/netrc\"))"
check "symlink: a two-hop chain resolves to the final file" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/npm-real\"))"
check "symlink: a relative link resolves too" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/pypirc-real\"))"
check "hidden dir symlink: an absolute link's target is denied" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/ssh/id_key\"))"
check "hidden dir symlink: a name with a space resolves" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/ssh/my key\"))"
check "hidden dir symlink: a link under ~/.config/gh is covered" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/gh/hosts.yml\"))"
check "hidden dir symlink: a link under ~/.aws is covered" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/aws-credentials\"))"
unset FAKE_COMMIT_FILE

echo "-- macOS: a link to a directory inside a hidden directory is denied and walked"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
mkdir -p "$T/dotfiles/nvim" "$T/dotfiles/keys" "$T/home/.config" "$T/home/.ssh"
echo secret >"$T/dotfiles/outside-secret"
ln -s "$T/dotfiles/outside-secret" "$T/dotfiles/nvim/inner"
echo secret >"$T/dotfiles/keys/id"
ln -s ../../dotfiles/nvim "$T/home/.config/nvim"
ln -s "$T/dotfiles/keys/" "$T/home/.ssh/keys"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
prof="$(cat "$TMPDIR/sbx.profile")"
check "dirlink: the run passes" eq "$(rec $KEY '.status')" pr
check "dirlink: a relative link to a directory denies the physical target tree" has "$prof" "(deny file-read* file-write* (subpath \"$(phys "$T/dotfiles/nvim")\"))"
check "dirlink: a link with a trailing slash denies the physical target tree" has "$prof" "(deny file-read* file-write* (subpath \"$(phys "$T/dotfiles/keys")\"))"
check "dirlink: a link inside the target tree is walked" has "$prof" "(deny file-read* file-write* (literal \"$(phys "$T/dotfiles")/outside-secret\"))"
unset FAKE_COMMIT_FILE

echo "-- macOS: a directory link cycle fails closed at the depth limit"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
mkdir -p "$T/home/.config"
ln -s "$T/home/.config" "$T/home/.config/self"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
check "cycle: the run does not reach pr" test "$(rec $KEY '.status')" != pr
check "cycle: the PR code never ran" test ! -e "$T/pr-code-ran"
check "cycle: the reason names the profile" has "$(rec $KEY '.reason')" 'sandbox-exec profile'
unset FAKE_COMMIT_FILE

echo "-- macOS: a hidden directory that cannot be listed fails closed"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
mkdir -p "$T/home/.ssh"
printf '#!/bin/bash\ncase " $* " in *" -type l "*) echo "find: simulated listing failure" >&2; exit 1 ;; esac\nexec /usr/bin/find "$@"\n' >"$FAKEBIN/find"
chmod +x "$FAKEBIN/find"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
unlink "$FAKEBIN/find"
check "unlistable: the run does not reach pr" test "$(rec $KEY '.status')" != pr
check "unlistable: the PR code never ran" test ! -e "$T/pr-code-ran"
check "unlistable: the reason names the profile" has "$(rec $KEY '.reason')" 'sandbox-exec profile'
unset FAKE_COMMIT_FILE

echo "-- macOS: a symlink loop on a hidden file fails closed"
fx_new_env
fx_cfg 'del(.allow_unsandboxed_checks)'
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
ln -s "$T/home/.loop-b" "$T/home/.netrc"
ln -s "$T/home/.netrc" "$T/home/.loop-b"
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
check "loop: the run does not reach pr" test "$(rec $KEY '.status')" != pr
check "loop: the PR code never ran" test ! -e "$T/pr-code-ran"
check "loop: the reason names the profile" has "$(rec $KEY '.reason')" 'sandbox-exec profile'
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
