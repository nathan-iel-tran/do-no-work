#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REAL_HOME="$HOME"
fail=0
base="" origin="" clone="" pusher="" home="" cap="" out="" rc=0 EXTRA_PATH=""
TOKEN="tok_SECRET_do_not_leak_123"
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
has() { grep -Eq -- "$1" <<<"$out"; }
TEMPLATE="$(mktemp -d)"
trap 'rm -rf "$TEMPLATE"' EXIT
gitq() { git -c user.name=T -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }

make_fake_curl() {
  mkdir -p "$base/fakebin"
  cat > "$base/fakebin/curl" <<'EOF'
#!/bin/bash
cat > /dev/null
printf '%s\n' "$*" >> "$CAP/argv"
case "$*" in
  *users/@me/channels*) echo '{"id":"chan1"}' ;;
  *) for a in "$@"; do case "$a" in '{"content"'*) printf '%s\n' "$a" >> "$CAP/payload" ;; esac; done
     if [ -e "$CAP/fail" ]; then exit 22; fi
     echo '{"id":"msg1"}' ;;
esac
EOF
  chmod +x "$base/fakebin/curl"
}

copy_repo() {
  mkdir -p "$1"
  (cd "$REPO" && git ls-files -co --exclude-standard | tar -cf "$1.tar" -T -)
  tar -xf "$1.tar" -C "$1"
}

build_template() {
  local seed="$TEMPLATE/seed"
  git init -q --bare -b main "$TEMPLATE/origin.git"
  copy_repo "$seed"
  git -C "$seed" init -q -b main
  git -C "$seed" add -A
  gitq -C "$seed" commit -q -m base
  git -C "$seed" remote add origin "$TEMPLATE/origin.git"
  git -C "$seed" push -q origin main
}

setup() {
  EXTRA_PATH=""
  base="$(mktemp -d)"
  origin="$base/origin.git"
  clone="$base/clone"
  pusher="$base/pusher"
  home="$base/home"
  cap="$base/cap"
  mkdir -p "$home/.config/claude-notify" "$cap"
  printf 'DISCORD_BOT_TOKEN=%s\nDISCORD_OWNER_ID=42\n' "$TOKEN" > "$home/.config/claude-notify/env"
  make_fake_curl
  git clone -q --bare "$TEMPLATE/origin.git" "$origin"
  git clone -q "$origin" "$pusher"
  git clone -q "$origin" "$clone"
  [ "$HOME" = "$REAL_HOME" ] && [ "$home" != "$REAL_HOME" ]
}

run_apply() {
  rc=0
  out="$(env -u DOTFILES_OVERLAY -u XDG_STATE_HOME -u XDG_DATA_HOME -u XDG_CONFIG_HOME -u TEAM_CONFIG_DIR -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE \
    HOME="$home" PATH="${EXTRA_PATH:+$EXTRA_PATH:}$PATH" CAP="$cap" CURL="$base/fakebin/curl" \
    CLAUDE_NOTIFY_ENV="$home/.config/claude-notify/env" GIT_NAME=T GIT_EMAIL=t@example.com \
    "$clone/bin/dnw-apply" --repo "$clone" "$@" </dev/null 2>&1)" || rc=$?
}

push_change() {
  mkdir -p "$(dirname "$pusher/$1")"
  printf '%s\n' "$2" >> "$pusher/$1"
  case "$1" in bin/*) chmod +x "$pusher/$1" ;; esac
  git -C "$pusher" add -A
  gitq -C "$pusher" commit -q -m "change $1"
  git -C "$pusher" push -q origin main
}

state() { echo "$home/.local/state/do-no-work/$1"; }
installed() { [ -e "$home/.claude/hooks/autonomy-gate.sh" ]; }
head_of() { git -C "$1" rev-parse HEAD; }

case_refusals() {
  echo "-- refusals"
  setup
  echo dirt >> "$clone/README.md"
  run_apply
  check "dirty tree exits 2" "[ $rc -eq 2 ] && has 'not clean'"
  check "dirty tree installs nothing" "! installed && [ ! -e '$(state applied)' ]"
  git -C "$clone" checkout -q -- README.md
  mkdir -p "$clone/overlay" && echo x > "$clone/overlay/mine.txt"
  git -C "$clone" checkout -q -b topic
  run_apply
  check "other branch exits 2" "[ $rc -eq 2 ] && has \"not the default branch 'main'\""
  git -C "$clone" checkout -q main
  echo local > "$clone/local.txt"
  git -C "$clone" add local.txt
  gitq -C "$clone" commit -q -m local
  run_apply
  check "ahead of origin exits 2" "[ $rc -eq 2 ] && has 'not on origin/main'"
  push_change bin/x-tool 'echo hi'
  run_apply
  check "diverged exits 2" "[ $rc -eq 2 ] && ! installed"
  check "diverged keeps local HEAD" "[ \"\$(git -C '$clone' log -1 --format=%s)\" = local ]"
  run_apply --repo "$base/nope"
  check "not a repo exits 2" "[ $rc -eq 2 ]"
  mkdir "$base/plain"
  rc=0; out="$(HOME="$home" "$REPO/bin/dnw-apply" --repo "$base/plain" 2>&1 </dev/null)" || rc=$?
  check "plain dir exits 2" "[ $rc -eq 2 ] && has 'not a git repo'"
}

case_first_run_and_ff() {
  echo "-- fast-forward, first run, state"
  setup
  push_change bin/x-tool '# new'
  run_apply
  check "behind: exits 0 or 1 from doctor" "[ $rc -le 1 ]"
  check "fast-forwarded to origin" "[ \"\$(head_of '$clone')\" = \"\$(head_of '$pusher')\" ]"
  check "installed" "installed"
  check "applied state written" "[ \"\$(cat '$(state applied)')\" = \"\$(head_of '$clone')\" ]"
  check "first run: no audit log" "[ ! -e '$(state audit.log)' ]"
  check "first run: no DM" "[ ! -e '$cap/payload' ]"
  check "summary line" "has 'applied none\\.\\.[0-9a-f]+, [0-9]+ files changed, overlay seeded no, guard change no, doctor [0-9]+ fail / [0-9]+ warn'"
  check "doctor output printed" "has '^ok +installed'"
  push_change bin/x-tool '# more'
  run_apply
  check "bin-only change: no audit" "[ ! -e '$(state audit.log)' ]"
  check "bin-only change: no DM" "[ ! -e '$cap/payload' ]"
  check "summary shows 1 file" "has ', 1 files changed, overlay seeded no, guard change no'"
  check "link mode kept" "[ -L '$home/.claude/hooks/autonomy-gate.sh' ]"
}

case_guard() {
  echo "-- guard change alert"
  setup
  run_apply
  push_change claude/hooks/autonomy-gate.sh '# tweak'
  run_apply
  check "audit line written" "grep -Eq '^[0-9T:Z-]+ [0-9a-f]+\\.\\.[0-9a-f]+ claude/hooks/autonomy-gate.sh\$' '$(state audit.log)'"
  check "DM sent with message" "grep -q 'guard hooks changed: claude/hooks/autonomy-gate.sh' '$cap/payload'"
  check "DM names audit path" "grep -q 'Audit: $home/.local/state/do-no-work/audit.log' '$cap/payload'"
  check "token never in argv" "! grep -q '$TOKEN' '$cap/argv'"
  check "summary says guard yes" "has 'guard change yes'"
  push_change claude/settings.example.json ' '
  touch "$cap/fail"
  run_apply
  check "notify failure warns but finishes" "has 'warning: Discord notify failed' && [ \"\$(cat '$(state applied)')\" = \"\$(head_of '$clone')\" ]"
  check "audit has two lines" "[ \"\$(wc -l < '$(state audit.log)')\" -eq 2 ]"
  local f
  for f in guard-log.sh guard_log.py block-secrets.sh worktree-guard.sh; do
    rm -f "$cap/payload"
    push_change "claude/hooks/$f" '# tweak'
    run_apply
    check "$f counts as a guard change" "grep -q 'guard hooks changed: claude/hooks/$f' '$cap/payload'"
  done
}

case_team_guard() {
  echo "-- software-team guard files"
  setup
  run_apply
  local f
  for f in bin/team-dispatch bin/team-lib.sh bin/team-authority.sh bin/team-recovery-lib.sh claude/agents/eng.md claude/agents/designer.md claude/agents/chief.md claude/hooks/team-chief-write-guard.sh claude/hooks/team-chief-after-write.sh; do
    rm -rf "$cap/payload" "$home/.local/state/do-no-work/audit.log"
    push_change "$f" '# tweak'
    run_apply
    check "$f audit line written" "grep -Eq '^[0-9T:Z-]+ [0-9a-f]+\\.\\.[0-9a-f]+ $f\$' '$(state audit.log)'"
    check "$f DM sent naming it" "grep -q 'guard hooks changed: $f' '$cap/payload'"
    check "$f summary says guard yes" "has 'guard change yes'"
  done
  rm -rf "$cap/payload" "$home/.local/state/do-no-work/audit.log"
  push_change bin/team-status '# tweak'
  run_apply
  check "bin/team-status: no audit line" "[ ! -e '$(state audit.log)' ]"
  check "bin/team-status: no DM" "[ ! -e '$cap/payload' ]"
  check "bin/team-status: summary says guard no" "has 'guard change no'"
  push_change bin/team-dispatch '# again'
  push_change bin/team-status '# and again'
  run_apply
  check "mixed change names only the guard file" "grep -Eq ' bin/team-dispatch\$' '$(state audit.log)' && ! grep -q 'team-status' '$(state audit.log)'"
}

case_overlay_and_copy() {
  echo "-- overlay seed once, copy mode"
  setup
  mkdir -p "$home/.dotfiles-backup/20200101000000/.claude/commands" "$home/.dotfiles-backup/20250101000000/.claude/commands"
  echo old > "$home/.dotfiles-backup/20200101000000/.claude/commands/log.md"
  echo newest > "$home/.dotfiles-backup/20250101000000/.claude/commands/log.md"
  run_apply
  check "seeded from newest backup" "[ \"\$(cat '$home/.config/do-no-work/overlay/claude/commands/log.md')\" = newest ]"
  check "summary says seeded" "has 'overlay seeded yes'"
  echo mine > "$home/.config/do-no-work/overlay/claude/commands/log.md"
  push_change bin/x-tool '# a'
  run_apply
  check "not seeded again" "has 'overlay seeded no' && [ \"\$(cat '$home/.config/do-no-work/overlay/claude/commands/log.md')\" = mine ]"
  setup
  HOME="$home" GIT_NAME=T GIT_EMAIL=t@example.com DOTFILES_SKIP_UPSTREAM=1 "$clone/install.sh" --no-deps --copy >/dev/null </dev/null
  push_change bin/x-tool '# a'
  run_apply
  check "copy mode kept" "[ -f '$home/.claude/hooks/autonomy-gate.sh' ] && [ ! -L '$home/.claude/hooks/autonomy-gate.sh' ]"
}

case_dry_run() {
  echo "-- dry run"
  setup
  mkdir -p "$home/.dotfiles-backup/20250101000000/.claude/commands"
  echo newest > "$home/.dotfiles-backup/20250101000000/.claude/commands/log.md"
  push_change bin/x-tool '# a'
  local before
  before="$(head_of "$clone")"
  run_apply --dry-run
  check "exit 0" "[ $rc -eq 0 ]"
  check "plan printed" "has 'dry run' && has 'would fast-forward: [0-9a-f]+\\.\\.[0-9a-f]+' && has 'would seed overlay: yes' && has 'would install: link mode' && has 'guard change: no'"
  check "no fast-forward" "[ \"\$(head_of '$clone')\" = '$before' ]"
  check "no applied file" "[ ! -e '$(state applied)' ] && [ ! -d '$home/.local/state/do-no-work' ]"
  check "nothing installed" "! installed && [ ! -d '$home/.config/do-no-work' ]"
  check "no DM" "[ ! -e '$cap/payload' ]"
}

case_notify_message() {
  echo "-- claude-notify --message"
  setup
  local n="$clone/claude/hooks/claude-notify.sh" r=0
  HOME="$home" CAP="$cap" CURL="$base/fakebin/curl" "$n" --message 'hello world' || r=$?
  check "sends and exits 0" "[ $r -eq 0 ] && grep -q 'hello world' '$cap/payload'"
  check "token not in argv" "! grep -q '$TOKEN' '$cap/argv'"
  r=0; HOME="$home" CAP="$cap" CURL="$base/fakebin/curl" "$n" --message 2>/dev/null || r=$?
  check "no text exits 2" "[ $r -eq 2 ]"
  r=0; HOME="$base/empty" CAP="$cap" CURL="$base/fakebin/curl" "$n" --message hi || r=$?
  check "no env file exits 1" "[ $r -eq 1 ]"
}

case_agent_worktree_ignored() {
  echo "-- agent worktrees"
  setup
  mkdir -p "$clone/.claude/worktrees/agent-x" && echo x > "$clone/.claude/worktrees/agent-x/file"
  run_apply
  check "agent worktree under .claude/worktrees does not dirty the tree" "! has 'not clean'"
  check "apply proceeds with an agent worktree present" "[ $rc -ne 2 ] && [ -e '$(state applied)' ]"
}

make_fake_drive_tools() {
  local d="$base/drivebin"
  mkdir -p "$d"
  cat > "$d/node" <<'EOF'
#!/bin/bash
if [ "${1:-}" = --version ]; then echo v24.1.0; exit 0; fi
printf 'node %s\n' "$*" >> "$CAP/drive"
exit 0
EOF
  cat > "$d/npm" <<'EOF'
#!/bin/bash
printf 'npm %s\n' "$*" >> "$CAP/drive"
[ "${1:-}" = ci ] || exit 0
[ ! -e "$CAP/npm-fail" ] || exit 1
mkdir -p node_modules/playwright node_modules/playwright-core
printf '{\n  "version": "1.66.0"\n}\n' > node_modules/playwright/package.json
printf '{\n  "browsers": [\n    {\n      "name": "chromium-headless-shell",\n      "revision": "1259"\n    }\n  ]\n}\n' > node_modules/playwright-core/browsers.json
EOF
  chmod +x "$d/node" "$d/npm"
  EXTRA_PATH="$d"
}

drive_rt() { echo "$home/.local/share/do-no-work/drive-runtime"; }
drive_key() { { cat "$clone/drive/package-lock.json" "$clone/drive/src/runtime-deps.mjs"; } | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-16; }
drive_calls() { grep -c '^npm ci' "$cap/drive" 2>/dev/null || true; }

case_drive_runtime() {
  echo "-- drive runtime refresh"
  setup
  make_fake_drive_tools
  run_apply
  check "never opted in: no drive runtime line" "! has 'drive runtime:'"
  check "never opted in: setup not run" "[ ! -e '$cap/drive' ]"
  mkdir -p "$(drive_rt)/deps/0123456789abcdef"
  : > "$(drive_rt)/deps/0123456789abcdef/READY"
  push_change drive/package-lock.json ' '
  run_apply --dry-run
  check "dry run with a ready old runtime and a new lockfile says yes" "has 'would rebuild drive runtime: yes'"
  check "dry run builds nothing" "[ ! -e '$cap/drive' ] && [ \"\$(ls '$(drive_rt)/deps')\" = 0123456789abcdef ]"
  run_apply
  local key
  key="$(drive_key)"
  check "lockfile changed: the runtime is rebuilt for the new key" "has 'drive runtime: rebuilt $key' && [ \"\$(drive_calls)\" = 1 ] && [ -f '$(drive_rt)/deps/$key/READY' ]"
  check "applied commit recorded" "[ \"\$(cat '$(state applied)')\" = \"\$(head_of '$clone')\" ]"
  run_apply
  check "already ready for this key: nothing rebuilt" "! has 'drive runtime:' && [ \"\$(drive_calls)\" = 1 ]"
  push_change drive/package-lock.json ' '
  run_apply --dry-run
  check "dry run after another lockfile change says yes" "has 'would rebuild drive runtime: yes'"
  touch "$cap/npm-fail"
  run_apply
  local doctor_rc=0
  env -u DOTFILES_OVERLAY -u DNW_DRIVE_HOME -u DNW_DRIVE_ENGINE -u XDG_DATA_HOME -u XDG_CONFIG_HOME -u TEAM_CONFIG_DIR HOME="$home" "$clone/bin/dnw-doctor" --repo "$clone" </dev/null >/dev/null 2>&1 || doctor_rc=$?
  check "failed rebuild: prints the failure line" "has 'drive runtime: setup failed, run dnw-drive setup'"
  check "failed rebuild: applied commit still recorded" "[ \"\$(cat '$(state applied)')\" = \"\$(head_of '$clone')\" ]"
  check "failed rebuild: exit code is the doctor's" "[ $rc -eq $doctor_rc ]"
  check "failed rebuild: no READY for the new key" "[ ! -e '$(drive_rt)/deps/$(drive_key)/READY' ]"
  setup
  make_fake_drive_tools
  push_change drive/package-lock.json ' '
  run_apply --dry-run
  check "dry run with no runtime says no" "has 'would rebuild drive runtime: no'"
}

build_template
case_refusals
case_notify_message
case_first_run_and_ff
case_guard
case_team_guard
case_overlay_and_copy
case_dry_run
case_agent_worktree_ignored
case_drive_runtime
exit $fail
