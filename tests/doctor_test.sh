#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOC="$REPO/bin/dnw-doctor"
fail=0
home=""
out=""
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

doctor() { env -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE -u XDG_DATA_HOME HOME="$home" "$DOC" "$@" </dev/null; }
has() { grep -Eq -- "$1" <<<"$out"; }
snap() { out="$(doctor "$@" || true)"; }
install_home() {
  home="$(mktemp -d)"
  HOME="$home" GIT_NAME=T GIT_EMAIL=t@example.com DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps "$@" >/dev/null </dev/null
}
write_settings() { jq "$1" "$REPO/claude/settings.example.json" > "$home/.claude/settings.json"; }

echo "-- clean link install"
install_home
write_settings .
snap
check "installed ok" 'has "^ok +installed"'
check "no installed drift" '! has "^(warn|fail) +installed"'
check "identity ok" 'has "^ok +identity"'
check "shell ok" 'has "^ok +shell"'
check "settings ok" 'has "^ok +settings"'
check "exit 0" 'doctor >/dev/null'

noperl="$(mktemp -d)"
IFS=: read -r -a path_dirs <<<"$PATH"
for dir in "${path_dirs[@]}"; do
  [ -d "$dir" ] || continue
  for f in "$dir"/*; do
    name="${f##*/}"
    case "$name" in perl | perl[0-9]*) continue ;; esac
    [ -x "$f" ] && [ ! -d "$f" ] && [ ! -e "$noperl/$name" ] && ln -s "$f" "$noperl/$name"
  done
done
out="$(PATH="$noperl" doctor || true)"
check "perl missing from PATH is a tools warning" 'has "^warn +tools +perl not on PATH"'
snap
check "perl on PATH is not warned about" '! has "perl not on PATH"'

echo "-- missing hook target"
mkdir -p "$home/trash"
mv "$home/.claude/hooks/stop-gate.sh" "$home/trash/"
snap
check "fail line" 'has "^fail +installed +missing ~/.claude/hooks/stop-gate.sh"'
check "fix line" 'has "fix: cd .*install.sh --no-deps"'
check "exit 1" '! doctor >/dev/null'
ln -s "$REPO/claude/hooks/stop-gate.sh" "$home/.claude/hooks/stop-gate.sh"

echo "-- symlink pointing elsewhere"
ln -sfn /nonexistent "$home/.claude/hooks/gate-self-merge.sh"
snap
check "warn line" 'has "^warn +installed +~/.claude/hooks/gate-self-merge.sh links to /nonexistent"'
check "warn exits 0" 'doctor >/dev/null'
ln -sfn "$REPO/claude/hooks/gate-self-merge.sh" "$home/.claude/hooks/gate-self-merge.sh"

echo "-- settings gaps"
write_settings 'del(.hooks.Stop) | del(.statusLine) | .permissions.deny |= map(select(. != "Bash(sudo:*)"))'
# shellcheck disable=SC2034 # read by the eval in check
before="$(cksum < "$home/.claude/settings.json")"
snap
check "missing Stop hook" 'has "^warn +settings +hook missing under Stop: bash ~/.claude/hooks/stop-gate.sh"'
check "fix names event" 'has "fix: add to ~/.claude/settings.json under hooks.Stop: bash ~/.claude/hooks/stop-gate.sh"'
check "missing deny" 'has "permissions.deny missing: Bash\(sudo:\*\)"'
check "missing statusLine" 'has "^warn +settings +statusLine"'
check "warns only, exit 0" 'doctor >/dev/null'
check "settings untouched" '[ "$before" = "$(cksum < "$home/.claude/settings.json")" ]'
printf '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "bash %s/.claude/hooks/stop-gate.sh"}]}]}}' "$home" > "$home/.claude/settings.json"
snap
check "absolute home path normalised" '! has "hook missing under Stop"'
check "other hooks still flagged" 'has "hook missing under PreToolUse"'

echo "-- identity and rc"
mv "$home/.gitconfig.local" "$home/trash/"
snap
check "identity fail" 'has "^fail +identity"'
check "identity fix" 'has "fix: git config -f ~/.gitconfig.local user.name .* git config -f ~/.gitconfig.local user.email"'
check "identity exit 1" '! doctor >/dev/null'
: > "$home/.bashrc"
: > "$home/.zshrc"
: > "$home/.bash_profile"
snap
check "rc warn" 'has "^warn +shell"'

echo "-- json"
snap --json
check "json is a non-empty array" 'jq -e "type == \"array\" and length > 0" <<<"$out" >/dev/null'
check "json identity fail with fix" 'jq -e "any(.[]; .status == \"fail\" and .area == \"identity\" and (.fix | length > 0))" <<<"$out" >/dev/null'
check "json exit 1" '! doctor --json >/dev/null'

echo "-- drive runtime"
install_home
write_settings .
drive_rt="$home/.local/share/do-no-work/drive-runtime"
drive_key="$(env -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE -u XDG_DATA_HOME HOME="$home" "$home/.local/bin/dnw-drive" list 2>&1 | sed -n 's/.*(key \([0-9a-f]*\)).*/\1/p' || true)"
spy="$(mktemp -d)"
printf '#!/bin/bash\necho "$0" >> "%s/called"\n' "$spy" > "$spy/npm"
cp "$spy/npm" "$spy/node"
chmod +x "$spy/npm" "$spy/node"
check "the key came from the installed engine" 'printf "%s" "$drive_key" | grep -Eq "^[0-9a-f]{16}$"'
snap
check "never set up: warn missing" 'has "^warn +tools +drive runtime missing"'
check "never set up: fix is dnw-drive setup" 'has "fix: dnw-drive setup"'
check "never set up: exit 0" 'doctor >/dev/null'
mkdir -p "$drive_rt/deps/0123456789abcdef"
: > "$drive_rt/deps/0123456789abcdef/READY"
snap
check "old key only: warn stale" 'has "^warn +tools +drive runtime stale" && ! has "drive runtime missing"'
check "stale: fix is dnw-drive setup" 'has "fix: dnw-drive setup"'
check "stale: exit 0" 'doctor >/dev/null'
mkdir -p "$drive_rt/deps/$drive_key"
: > "$drive_rt/deps/$drive_key/READY"
out="$(PATH="$spy:$PATH" doctor || true)"
check "ready: ok with the key" 'has "^ok +tools +drive runtime $drive_key\$"'
check "ready: no drive warning" '! has "drive runtime (missing|stale)"'
check "the check never calls npm or node" '[ ! -e "$spy/called" ]'
check "the check builds nothing" '[ ! -e "$drive_rt/browsers" ]'
snap --json
check "json: drive runtime is a tools finding" 'jq -e "any(.[]; .area == \"tools\" and (.detail | startswith(\"drive runtime \")))" <<<"$out" >/dev/null'
check "json: a drive finding is never fail" 'jq -e "all(.[] | select(.detail | startswith(\"drive runtime \")); .status != \"fail\")" <<<"$out" >/dev/null'

echo "-- stale copy"
install_home --copy
mkdir -p "$home/.claude/skills/backlog/__pycache__"
echo bytecode > "$home/.claude/skills/backlog/__pycache__/generate.pyc"
echo '# local edit' >> "$home/.claude/hooks/autonomy-gate.sh"
snap
check "stale copy warns" 'has "^warn +installed +~/.claude/hooks/autonomy-gate.sh differs"'
check "fix suggests --copy" 'has "install.sh --no-deps --copy"'
check "only the edited file (bytecode caches are not drift)" '[ "$(grep -Ec "^(warn|fail) +installed" <<<"$out")" -eq 1 ] || { grep -E "^(warn|fail) +installed" <<<"$out" >&2; false; }'
exit $fail
