#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOC="$REPO/bin/dnw-doctor"
fail=0
home=""
out=""
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

doctor() {
  local tc=(-u TEAM_CONFIG_DIR)
  [ -z "${DOC_TEAM_CONFIG_DIR:-}" ] || tc=(TEAM_CONFIG_DIR="$DOC_TEAM_CONFIG_DIR")
  env -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE -u XDG_DATA_HOME -u XDG_CONFIG_HOME "${tc[@]}" HOME="$home" /bin/bash "$DOC" "$@" </dev/null
}
has() { grep -Eq -- "$1" <<<"$out"; }
snap() { out="$(doctor "$@" || true)"; }
install_home() {
  home="$(mktemp -d)"
  HOME="$home" GIT_NAME=T GIT_EMAIL=t@example.com DOTFILES_SKIP_UPSTREAM=1 /bin/bash "$REPO/install.sh" --no-deps "$@" >/dev/null </dev/null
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

needed_tools=(perl openssl curl)
base_path="$(mktemp -d)"
IFS=: read -r -a path_dirs <<<"$PATH"
for dir in "${path_dirs[@]}"; do
  [ -d "$dir" ] || continue
  for f in "$dir"/*; do
    name="${f##*/}"
    case "$name" in perl | perl[0-9]* | openssl | curl) continue ;; esac
    [ -x "$f" ] && [ ! -d "$f" ] && [ ! -e "$base_path/$name" ] && ln -s "$f" "$base_path/$name"
  done
done
path_without() {
  local skip="$1" t d
  d="$(mktemp -d)"
  for t in "${needed_tools[@]}"; do
    [ "$t" = "$skip" ] || ln -s "$(command -v "$t")" "$d/$t"
  done
  printf '%s:%s' "$base_path" "$d"
}
for tool in "${needed_tools[@]}"; do
  out="$(PATH="$(path_without "$tool")" doctor || true)"
  check "$tool missing from PATH is a tools warning" "has \"^warn +tools +$tool not on PATH\""
done
snap
check "perl, openssl and curl on PATH are not warned about" '! has "(perl|openssl|curl) not on PATH"'

echo "-- python3 with PyYAML"
nopy="$(mktemp -d)"
printf '#!/bin/bash\nexit 1\n' > "$nopy/python3"
chmod +x "$nopy/python3"
out="$(PATH="$nopy:$PATH" doctor || true)"
check "python3 without PyYAML is a tools warning" 'has "^warn +tools +python3 with PyYAML missing"'
check "python3 without PyYAML only warns" 'PATH="$nopy:$PATH" doctor >/dev/null'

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
write_settings '(.hooks.PreToolUse[].hooks[] | select(.command | test("gate-self-merge")) | .if) = "Bash(gh pr:*)"'
snap
check "old gate-self-merge if flagged" 'has "^warn +settings +hook filter differs under PreToolUse: bash ~/.claude/hooks/gate-self-merge.sh has if .Bash\(gh pr:\*\)., the example has if .none."'
check "filter fix says delete the if" 'has "delete the \"if\" line on bash ~/.claude/hooks/gate-self-merge.sh"'
write_settings 'del(.hooks.PostToolUse[].hooks[] | select(.command | test("post-pr-create")) | .if)'
snap
check "missing if flagged with the example's if" 'has "hook filter differs under PostToolUse: bash ~/.claude/hooks/post-pr-create.sh has if .none., the example has if .Bash\(gh pr create:\*\)."'
check "missing if fix says set the if" 'has "set \"if\" to Bash\(gh pr create:\*\) on bash ~/.claude/hooks/post-pr-create.sh"'
write_settings .
snap
check "matching filters not flagged" '! has "hook filter differs"'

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
drive_key="$(env -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE -u XDG_DATA_HOME HOME="$home" /bin/bash "$home/.local/bin/dnw-drive" list 2>&1 | sed -n 's/.*(key \([0-9a-f]*\)).*/\1/p' || true)"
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

echo "-- team timers"
install_home
write_settings .
stub_dir="$(mktemp -d)"
export STUB_DIR="$stub_dir"
cat >"$stub_dir/team-schedule" <<'STUB'
#!/bin/bash
touch "$STUB_DIR/called"
[ "${1:-}" = next ] || exit 2
cat "$STUB_DIR/stdout"
cat "$STUB_DIR/stderr" >&2
exit "$(cat "$STUB_DIR/rc")"
STUB
chmod +x "$stub_dir/team-schedule"
ln -sfn "$stub_dir/team-schedule" "$home/.local/bin/team-schedule"
stub_next() { printf '%s\n' "$1" >"$stub_dir/stdout"; printf '%s\n' "$2" >"$stub_dir/stderr"; printf '%s\n' "$3" >"$stub_dir/rc"; }
team_cfg_dir="$home/.config/do-no-work/team"
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":"2026-12-26T15:30:00Z","miner":"2026-12-27T16:30:00Z","unknown":{}}' "team-schedule: scheduler systemd (auto)" 0
snap
check "no team config: no team finding" '! has "^(ok|warn|fail) +team "'
check "no team config: team-schedule is never run" '[ ! -e "$stub_dir/called" ]'
mkdir -p "$team_cfg_dir"
printf '%s\n' '{}' >"$team_cfg_dir/config.json"
snap
check "both timers scheduled: ok with both times" 'has "^ok +team +next librarian 2026-12-26T15:30:00Z, miner 2026-12-27T16:30:00Z$"'
check "both timers scheduled: no team warning" '! has "^warn +team "'
check "both timers scheduled: the doctor ran team-schedule next" '[ -e "$stub_dir/called" ]'
stub_next '{"scheduler":"systemd","dispatch":"2026-12-26T03:40:00Z","librarian":"2026-12-26T15:30:00Z","miner":null,"unknown":{"miner":"dnw-team-miner.timer has no next run"}}' "" 0
snap
check "miner missing: warns naming the miner" 'has "^warn +team +no next run for: miner$"'
check "miner missing: the fix is team-schedule install" 'has "fix: team-schedule install"'
check "miner missing: no ok team line" '! has "^ok +team "'
check "miner missing: exit stays 0" 'doctor >/dev/null'
stub_next '{"scheduler":"launchd","dispatch":null,"librarian":null,"miner":null,"unknown":{}}' "" 0
snap
check "librarian and miner missing: both are named" 'has "^warn +team +no next run for: librarian, miner$"'
check "dispatch is never reported" '! has "^warn +team .*dispatch"'
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":"2026-12-26T15:30:00Z","miner":"2026-12-27T16:30:00Z","gc":null,"unknown":{"gc":"dnw-team-gc.timer has no next run; run team-schedule install"}}' "" 0
snap
check "gc null: warns naming gc" 'has "^warn +team +no next run for: gc$"'
check "gc null: the fix is team-schedule install" 'has "fix: team-schedule install"'
check "gc null: no ok team line" '! has "^ok +team "'
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":"2026-12-26T15:30:00Z","miner":"2026-12-27T16:30:00Z","gc":"2026-12-28T04:00:00Z","unknown":{}}' "" 0
snap
check "all four present: ok names gc too" 'has "^ok +team +next librarian 2026-12-26T15:30:00Z, miner 2026-12-27T16:30:00Z, gc 2026-12-28T04:00:00Z$"'
check "all four present: no team warning" '! has "^warn +team "'
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":"2026-12-26T15:30:00Z","miner":"2026-12-27T16:30:00Z","unknown":{}}' "" 0
snap
check "no gc key (old team-schedule): ok without gc, no warning" 'has "^ok +team +next librarian 2026-12-26T15:30:00Z, miner 2026-12-27T16:30:00Z$" && ! has "^warn +team "'
stub_next 'null' "" 0
snap
check "bare JSON null: warns for librarian and miner, not a JSON error" 'has "^warn +team +no next run for: librarian, miner$"'
stub_next "" "team-schedule: scheduler systemd (auto)
team-schedule: no team timer is installed or scheduled for systemd; run team-schedule install" 1
snap
check "no timer installed: warns with the reason, not the auto notice" 'has "^warn +team +cannot read the team timers: team-schedule: no team timer is installed" && ! has "scheduler systemd \(auto\)"'
check "no timer installed: the fix is team-schedule install" 'has "fix: team-schedule install"'
check "no timer installed: exit stays 0" 'doctor >/dev/null'
stub_next "" "team-schedule: only the dispatch agent is loaded and launchd does not expose when its StartInterval job fires next; no time is known; run team-schedule install" 1
snap
check "only the dispatch agent loaded: the fix is team-schedule install" 'has "^warn +team +cannot read the team timers: team-schedule: only the dispatch agent is loaded" && has "fix: team-schedule install"'
stub_next "" "team-schedule: scheduler systemd (auto)
team-schedule: systemctl --user list-timers --output=json gave no JSON array (needs systemd 250 or newer): x" 1
snap
check "an old systemd warns with its reason and no install fix" 'has "^warn +team +cannot read the team timers: team-schedule: systemctl --user list-timers --output=json gave no JSON array" && has "fix: team-schedule next" && ! has "fix: team-schedule install"'
stub_next "" "team-schedule: team: config: bad key" 2
snap
check "a config error warns with the reason and no install fix" 'has "^warn +team +cannot read the team timers: team-schedule: team: config: bad key" && has "fix: team-schedule next" && ! has "fix: team-schedule install"'
stub_next "" "" 3
snap
check "a failure with no message names the exit code" 'has "^warn +team +cannot read the team timers: team-schedule next exited 3"'
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":null,"miner":null,"unknown":{}}' "" 0
out="$(doctor --json || true)"
check "json: the team finding has the team area and a fix" 'jq -e "any(.[]; .area == \"team\" and .status == \"warn\" and (.fix | length > 0))" <<<"$out" >/dev/null'
ln -sfn /nonexistent/team-schedule "$home/.local/bin/team-schedule"
rm -f "$stub_dir/called"
snap
check "team-schedule not installed: no team finding" '! has "^(ok|warn|fail) +team "'
ln -sfn "$stub_dir/team-schedule" "$home/.local/bin/team-schedule"
alt_cfg="$(mktemp -d)"
printf '%s\n' '{}' >"$alt_cfg/config.json"
rm -f "$team_cfg_dir/config.json"
stub_next '{"scheduler":"systemd","dispatch":null,"librarian":"2026-12-26T15:30:00Z","miner":"2026-12-27T16:30:00Z","unknown":{}}' "" 0
snap
check "no config at the default path: nothing runs" '! has "^(ok|warn|fail) +team "'
DOC_TEAM_CONFIG_DIR="$alt_cfg" snap
check "TEAM_CONFIG_DIR picks the config" 'has "^ok +team +next librarian"'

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
