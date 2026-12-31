#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_NOSYSTEM=1 DOTFILES_SKIP_UPSTREAM=1 GIT_NAME=t GIT_EMAIL=t@example.com
unset XDG_CONFIG_HOME GIT_DIR GIT_WORK_TREE
RC_LINE='export PATH="$HOME/.local/share/do-no-work/guard/bin:$PATH"'
rcs() { if [ "$(uname)" = Darwin ]; then echo "$HOME/.bash_profile $HOME/.zshrc"; else echo "$HOME/.bashrc"; fi; }
rc_lines() {
  local f
  for f in $(rcs); do [ "$(grep -cxF "$RC_LINE" "$f")" = "$1" ] || return 1; done
}
mkdir "$TMP/no"
for tool in npm npx brew uv curl; do
  printf '#!/bin/bash\necho "%s $*" >>"%s"\necho "test bug: the real %s would have run" >&2\nexit 97\n' "$tool" "$TMP/reached" "$tool" >"$TMP/no/$tool"
  chmod +x "$TMP/no/$tool"
done
export PATH="$TMP/no:$PATH" npm_config_prefix="$TMP/npm"
install() {
  rc=0
  out=$("$REPO/install.sh" --no-deps "$@" 2>&1 </dev/null) || rc=$?
}

export HOME="$TMP/link"
G="$HOME/.local/share/do-no-work/guard"
mkdir -p "$HOME"
install
install
check "link mode: both files are links into the checkout and executable" '[ "$rc" = 0 ] && [ "$(readlink "$G/bin/gh")" = "$REPO/guard/gh" ] && [ "$(readlink "$G/pre-push")" = "$REPO/guard/pre-push" ] && [ -x "$G/bin/gh" ] && [ -x "$G/pre-push" ]'
check "the PATH line is in each rc file once, after the dotfiles line" 'rc_lines 1 && [ "$(tail -n 1 "$(rcs | cut -d" " -f1)")" = "$RC_LINE" ]'
check "a second run makes no backup" '[ ! -d "$HOME/.dotfiles-backup" ]'
check "the installed wrapper runs as gh from the PATH line" '[ "$(PATH="/usr/bin:/bin" bash -c "$RC_LINE; command -v gh")" = "$HOME/.local/share/do-no-work/guard/bin/gh" ]'

echo "# mine" >>"$(rcs | cut -d" " -f1)"
install --remove-action-guard
check "remove: files and the PATH line are gone, other rc lines stay, and nothing is installed" '[ "$rc" = 0 ] && [[ "$out" != *"Open a new shell"* ]] && [ ! -e "$G/bin/gh" ] && [ ! -L "$G/bin/gh" ] && [ ! -e "$G/pre-push" ] && rc_lines 0 && grep -qx "# mine" "$(rcs | cut -d" " -f1)" && grep -q dotfiles.sh "$(rcs | cut -d" " -f1)"'
install
check "after remove an install skips the action guard and says so" '[ "$rc" = 0 ] && [ ! -e "$G/bin/gh" ] && rc_lines 0 && [[ "$out" == *"action guard: skipped"* ]]'
rm -f "$HOME/.config/do-no-work/no-action-guard"
install
check "without the opt-out file it is installed again" '[ -x "$G/bin/gh" ] && rc_lines 1'

export HOME="$TMP/copy"
G="$HOME/.local/share/do-no-work/guard"
mkdir -p "$HOME"
install --copy
install --copy
check "copy mode: regular executable files, no backup on a rerun" '[ "$rc" = 0 ] && [ ! -L "$G/bin/gh" ] && [ -x "$G/bin/gh" ] && [ ! -L "$G/pre-push" ] && [ -x "$G/pre-push" ] && [ ! -d "$HOME/.dotfiles-backup" ]'

export HOME="$TMP/unterminated"
mkdir -p "$HOME"
for f in $(rcs); do printf '%s\n%s' '[ -f "$HOME/.config/dotfiles/dotfiles.sh" ] && . "$HOME/.config/dotfiles/dotfiles.sh"' "alias ll='ls -l'" >"$f"; done
install
rc_keeps_last_line() { local f; for f in $(rcs); do grep -qxF "alias ll='ls -l'" "$f" && [ "$(grep -c "" "$f")" = 3 ] || return 1; done; }
check "an rc file with no final newline keeps its last line whole" '[ "$rc" = 0 ] && rc_lines 1 && rc_keeps_last_line'

export HOME="$TMP/home"
G="$HOME/.local/share/do-no-work/guard"
mkdir -p "$HOME" "$TMP/many/plain"
repo() { git init -q -b feature "$1" && git -C "$1" config user.email t@example.com && git -C "$1" config user.name t; }
shim() { grep -qx 'DNW_SHIM=dnw-action-guard-shim' "$1" 2>/dev/null; }
A="$TMP/many/a" B="$TMP/many/b"
repo "$A"
repo "$B"
printf '#!/bin/bash\nexit 9\n' >"$B/.git/hooks/pre-push"
chmod +x "$B/.git/hooks/pre-push"
install --guard-repos "$TMP/many"
check "every repo directly under DIR is enrolled" '[ "$rc" = 0 ] && shim "$A/.git/hooks/pre-push" && [ -x "$A/.git/hooks/pre-push" ] && shim "$B/.git/hooks/pre-push" && [ ! -e "$A/.git/hooks/pre-push.dnw-chained" ]'
check "an existing hook is chained, not replaced" '[ "$(sed -n 2p "$B/.git/hooks/pre-push.dnw-chained")" = "exit 9" ] && [ -x "$B/.git/hooks/pre-push.dnw-chained" ]'
install --guard-repos "$B"
check "enrolling twice changes nothing" '[ "$rc" = 0 ] && [[ "$out" == *"already enrolled"* ]] && shim "$B/.git/hooks/pre-push" && [ "$(sed -n 2p "$B/.git/hooks/pre-push.dnw-chained")" = "exit 9" ]'
rc=0
"$B/.git/hooks/pre-push" origin url </dev/null || rc=$?
check "with no guard installed the shim runs the chained hook" '[ "$rc" = 9 ]'
rc=0
"$A/.git/hooks/pre-push" origin url </dev/null || rc=$?
check "with no guard and no chained hook the shim exits 0" '[ "$rc" = 0 ]'

mv "$B/.git/hooks/pre-push" "$B/.git/hooks/pre-push.legacy"
printf '#!/bin/bash\nexit 0\n' >"$B/.git/hooks/pre-push"
install --guard-repos "$B"
check "a shim moved to pre-push.legacy still counts as enrolled" '[ "$rc" = 0 ] && ! shim "$B/.git/hooks/pre-push" && shim "$B/.git/hooks/pre-push.legacy"'
rc=0
"$B/.git/hooks/pre-push.legacy" origin url </dev/null || rc=$?
check "the moved shim still finds its chained hook" '[ "$rc" = 9 ]'
install --unguard-repos "$TMP/many"
check "un-enrol restores the chained hook under the shim's name" '[ "$rc" = 0 ] && [ ! -e "$A/.git/hooks/pre-push" ] && [ "$(sed -n 2p "$B/.git/hooks/pre-push.legacy")" = "exit 9" ] && [ ! -e "$B/.git/hooks/pre-push.dnw-chained" ] && [ "$(sed -n 2p "$B/.git/hooks/pre-push")" = "exit 0" ]'

C="$TMP/tracked"
repo "$C"
mkdir "$C/.hooks"
git -C "$C" config core.hooksPath .hooks
install --guard-repos "$C"
check "a hooks path inside the work tree is skipped" '[ "$rc" = 1 ] && [[ "$out" == *"skipped $C"*"outside its git directory"* ]] && [ -z "$(ls -A "$C/.hooks")" ]'
mkdir "$TMP/global-hooks"
echo theirs >"$TMP/global-hooks/pre-push"
git config --global core.hooksPath "$TMP/global-hooks"
repo "$TMP/under-global"
install --guard-repos "$TMP/under-global"
check "a global hooks path is skipped and its hook is left alone" '[ "$rc" = 1 ] && [[ "$out" == *"skipped $TMP/under-global"*"core.hooksPath"* ]] && [ "$(cat "$TMP/global-hooks/pre-push")" = theirs ] && [ "$(ls "$TMP/global-hooks")" = pre-push ] && [ ! -e "$TMP/under-global/.git/hooks/pre-push" ]'
install --unguard-repos "$TMP/under-global"
check "un-enrol skips a global hooks path too" '[ "$rc" = 1 ] && [ "$(cat "$TMP/global-hooks/pre-push")" = theirs ]'
git config --global --unset core.hooksPath
P="$TMP/precommit"
repo "$P"
printf '%s\n' '#!/bin/bash' '# File generated by pre-commit: https://pre-commit.com' 'legacy="${BASH_SOURCE[0]}.legacy"' '[ ! -x "$legacy" ] || "$legacy" "$@" || exit $?' 'echo pre-commit-ran' >"$P/.git/hooks/pre-push"
printf '#!/bin/bash\nexit 9\n' >"$P/.git/hooks/pre-push.legacy"
chmod +x "$P/.git/hooks/pre-push" "$P/.git/hooks/pre-push.legacy"
install --guard-repos "$P"
check "a pre-commit pre-push stays in place and the shim becomes its legacy hook" '[ "$rc" = 0 ] && grep -q "generated by pre-commit" "$P/.git/hooks/pre-push" && shim "$P/.git/hooks/pre-push.legacy" && [ "$(sed -n 2p "$P/.git/hooks/pre-push.dnw-chained")" = "exit 9" ]'
rc=0
"$P/.git/hooks/pre-push" origin url </dev/null >/dev/null || rc=$?
check "pre-commit's hook reaches the earlier legacy hook through the shim" '[ "$rc" = 9 ]'
install --guard-repos "$P"
check "enrolling a pre-commit repo twice changes nothing" '[ "$rc" = 0 ] && [[ "$out" == *"already enrolled"* ]] && grep -q "generated by pre-commit" "$P/.git/hooks/pre-push" && [ "$(sed -n 2p "$P/.git/hooks/pre-push.dnw-chained")" = "exit 9" ]'
install --unguard-repos "$P"
check "un-enrol puts the legacy hook back under pre-commit's hook" '[ "$rc" = 0 ] && [ "$(sed -n 2p "$P/.git/hooks/pre-push.legacy")" = "exit 9" ] && [ ! -e "$P/.git/hooks/pre-push.dnw-chained" ] && grep -q "generated by pre-commit" "$P/.git/hooks/pre-push"'
rm -f "$P/.git/hooks/pre-push.legacy"
install --guard-repos "$P"
out=$("$P/.git/hooks/pre-push" origin url </dev/null) || rc=$?
check "a pre-commit repo with no legacy hook gets the shim alone" '[ "$rc" = 0 ] && shim "$P/.git/hooks/pre-push.legacy" && [ ! -e "$P/.git/hooks/pre-push.dnw-chained" ] && [ "$out" = pre-commit-ran ]'
D="$TMP/taken"
repo "$D"
echo mine >"$D/.git/hooks/pre-push"
echo older >"$D/.git/hooks/pre-push.dnw-chained"
install --guard-repos "$D"
check "a taken chained name is never overwritten" '[ "$rc" = 1 ] && [[ "$out" == *"already exists"* ]] && [ "$(cat "$D/.git/hooks/pre-push")" = mine ] && [ "$(cat "$D/.git/hooks/pre-push.dnw-chained")" = older ]'
F="$TMP/dangling"
repo "$F"
ln -s "$TMP/absent-hook" "$F/.git/hooks/pre-push"
install --guard-repos "$F"
check "a hook that is a dangling link is chained too" '[ "$rc" = 0 ] && shim "$F/.git/hooks/pre-push" && [ "$(readlink "$F/.git/hooks/pre-push.dnw-chained")" = "$TMP/absent-hook" ]'
install --unguard-repos "$F"
check "un-enrol puts a dangling link back" '[ "$rc" = 0 ] && [ "$(readlink "$F/.git/hooks/pre-push")" = "$TMP/absent-hook" ] && [ ! -L "$F/.git/hooks/pre-push.dnw-chained" ]'
repo "$TMP/outer"
mkdir "$TMP/outer/sub"
repo "$TMP/outer/sub/inner"
install --guard-repos "$TMP/outer/sub"
check "a directory inside a repo enrols the repos under it, not the repo around it" '[ "$rc" = 0 ] && shim "$TMP/outer/sub/inner/.git/hooks/pre-push" && [ ! -e "$TMP/outer/.git/hooks/pre-push" ]'
mkdir "$TMP/mixed"
repo "$TMP/mixed/bad"
mkdir "$TMP/mixed/bad/.hooks"
git -C "$TMP/mixed/bad" config core.hooksPath .hooks
repo "$TMP/mixed/good"
install --guard-repos "$TMP/mixed"
check "one skipped repo fails the run after the others are enrolled" '[ "$rc" = 1 ] && shim "$TMP/mixed/good/.git/hooks/pre-push"'
for f in $(rcs); do printf '%s\n' "$RC_LINE" >"$f"; done
install --remove-action-guard
rcs_empty() { local f; for f in $(rcs); do [ -e "$f" ] && [ ! -s "$f" ] || return 1; done; }
rcs_absent() { local f; for f in $(rcs); do [ ! -e "$f" ] || return 1; done; }
check "remove empties an rc file that held only the PATH line" '[ "$rc" = 0 ] && rcs_empty'
for f in $(rcs); do rm -f "$f"; done
install --remove-action-guard
check "remove with no rc file creates none" '[ "$rc" = 0 ] && rcs_absent'
RC1="$(rcs | cut -d" " -f1)"
OPT_OUT="$HOME/.config/do-no-work/no-action-guard"
mkdir "$TMP/rc-tmp" "$TMP/badgrep"
seed_rc() {
  printf '%s\n%s\n' "# mine" "$RC_LINE" >"$RC1"
  rm -f "$OPT_OUT"
}
kept_line() { [ "$rc" = 1 ] && [[ "$out" == *"$1"*"$RC1"*"still has the PATH line"* ]] && [ "$(cat "$RC1")" = "# mine"$'\n'"$RC_LINE" ] && [ ! -e "$OPT_OUT" ] && [ -z "$(ls -A "$TMP/rc-tmp")" ]; }
seed_rc
TMPDIR="$TMP/absent-dir" install --remove-action-guard
check "remove with no place for a temporary file fails and leaves the rc file whole" 'kept_line "cannot make a temporary file"'
if [ "$(id -u)" != 0 ]; then
  seed_rc
  chmod a-w "$RC1"
  TMPDIR="$TMP/rc-tmp" install --remove-action-guard
  chmod u+w "$RC1"
  check "remove with an rc file it cannot write fails, says so and leaves no temporary file" 'kept_line "cannot write"'
fi
REAL_CAT="$(command -v cat)"
mkdir "$TMP/cutcat" "$TMP/deadcat"
printf '#!/bin/bash\ncase "${1:-}" in *.new) ls -l "$1" "${1%%.new}" >"%s"; printf "# mi"; exit 1 ;; esac\nexec "%s" "$@"\n' "$TMP/copy-modes" "$REAL_CAT" >"$TMP/cutcat/cat"
printf '#!/bin/bash\ncase "${1:-}" in *.new) printf "# mi"; exit 1 ;; */dnw-rc.*) exit 1 ;; esac\nexec "%s" "$@"\n' "$REAL_CAT" >"$TMP/deadcat/cat"
chmod +x "$TMP/cutcat/cat" "$TMP/deadcat/cat"
seed_rc
umask 022
PATH="$TMP/cutcat:$PATH" TMPDIR="$TMP/rc-tmp" install --remove-action-guard
check "remove whose write of the rc file stops partway puts the rc file back" 'kept_line "cannot rewrite"'
check "the temporary copies of the rc file are readable by the user only" '[ "$(cut -c1-10 "$TMP/copy-modes" | sort -u)" = "-rw-------" ] && [ "$(grep -c "" "$TMP/copy-modes")" = 2 ]'
seed_rc
PATH="$TMP/deadcat:$PATH" TMPDIR="$TMP/rc-tmp" install --remove-action-guard
kept_copy() { local c; c="$(ls "$TMP/rc-tmp")" && [[ "$out" == *"cannot put it back"*"$TMP/rc-tmp/$c"* ]] && [ "$(cat "$TMP/rc-tmp/$c")" = "# mine"$'\n'"$RC_LINE" ]; }
check "remove that cannot put the rc file back keeps one complete copy and names it" '[ "$rc" = 1 ] && [ ! -e "$OPT_OUT" ] && kept_copy'
rm -f "$TMP/rc-tmp"/*
rm -f "$RC1"
printf '%s\n%s\n' "# mine" "$RC_LINE" >"$TMP/linked-rc"
chmod 640 "$TMP/linked-rc"
ln -s "$TMP/linked-rc" "$RC1"
TMPDIR="$TMP/rc-tmp" install --remove-action-guard
check "remove keeps an rc file that is a link, and its mode" '[ "$rc" = 0 ] && [ -L "$RC1" ] && [ "$(cat "$TMP/linked-rc")" = "# mine" ] && [ "$(ls -l "$TMP/linked-rc" | cut -c1-10)" = "-rw-r-----" ] && [ -z "$(ls -A "$TMP/rc-tmp")" ]'
rm -f "$RC1"
REAL_GREP="$(command -v grep)"
printf '#!/bin/bash\n[ "$1" != -vxF ] || exit 2\nexec "%s" "$@"\n' "$REAL_GREP" >"$TMP/badgrep/grep"
chmod +x "$TMP/badgrep/grep"
seed_rc
PATH="$TMP/badgrep:$PATH" TMPDIR="$TMP/rc-tmp" install --remove-action-guard
check "remove whose filter of the rc file fails does not write the rc file" 'kept_line "cannot rewrite"'
for f in $(rcs); do rm -f "$f"; done
rm -rf "$HOME/.config"
E="$TMP/wt"
git -C "$A" commit -q --allow-empty -m one
git -C "$A" worktree add -q "$E" -b side
install --guard-repos "$E"
check "a linked worktree enrols the shared hooks directory" '[ "$rc" = 0 ] && shim "$A/.git/hooks/pre-push"'
install --guard-repos "$TMP/many/plain"
check "a directory with no repo exits 2" '[ "$rc" = 2 ] && [[ "$out" == *"no git repository"* ]]'
install --guard-repos "$TMP/absent"
check "a missing directory exits 2" '[ "$rc" = 2 ] && [[ "$out" == *"not a directory"* ]]'
install --unguard-repos
check "a flag with no directory exits 2" '[ "$rc" = 2 ] && [[ "$out" == *"needs a directory"* ]]'
check "none of the repo flags installed anything" '[ ! -e "$HOME/.claude" ] && [ ! -e "$HOME/.local" ]'
check "OpenSpec is pinned to the version CI runs" 'grep -qF " @fission-ai/openspec@1.7.0 " "$REPO/install.sh"'
check "no package manager was reached" '[ ! -e "$TMP/reached" ]'

[ "$fail" = 0 ] && echo "all action_guard_install tests passed"
exit "$fail"
