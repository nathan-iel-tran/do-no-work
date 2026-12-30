#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

sourced_libs_executable() { (cd "$REPO" && for f in bin/*.sh; do [ ! -x "$f" ] || printf '%s\n' "$f"; done); }

run_mode() {
  local mode="$1" home
  home="$(mktemp -d)"
  printf 'Test User\ntest@example.com\n' |
    HOME="$home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps $mode >/dev/null
  echo "-- mode: ${mode:-link}"
  check "hook installed"        "[ -e '$home/.claude/hooks/autonomy-gate.sh' ]"
  check "rules.d installed beside the hooks" "[ -e '$home/.claude/rules.d/block-pass-noninteractive.md' ]"
  check "rules-gate finds them" "printf '%s' '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"pass personal/x\"}}' | HOME='$home' bash '$home/.claude/hooks/rules-gate.sh' | grep -q deny"
  check "agent installed"       "[ -e '$home/.claude/agents/reviewer.md' ]"
  check "command installed"     "[ -e '$home/.claude/commands/log.md' ]"
  check "skill installed"       "[ -e '$home/.claude/skills/tighten/SKILL.md' ]"
  check "floor skill installed" "[ -e '$home/.claude/skills/floor/SKILL.md' ]"
  check "bin script installed"  "[ -x '$home/.local/bin/safe-worktree-remove' ]"
  check "knowledge helper installed and executable" "[ -x '$home/.local/bin/team-knowledge' ] && '$home/.local/bin/team-knowledge' --help | grep -q 'Usage: team-knowledge'"
  check "chief write guard and after-write hooks installed" "[ -f '$home/.claude/hooks/team-chief-write-guard.sh' ] && [ -f '$home/.claude/hooks/team-chief-after-write.sh' ]"
  check "chief agent wires the guard from the installed hooks dir" "grep -q 'hooks/team-chief-write-guard.sh' '$home/.claude/agents/chief.md'"
  check "verify runner installed and executable" "[ -x '$home/.local/bin/dnw-verify' ] && '$home/.local/bin/dnw-verify' --help | grep -q 'Usage: dnw-verify'"
  check "drive runner installed and executable" "[ -x '$home/.local/bin/dnw-drive' ]"
  check "drive engine installed with its lockfile" "cmp -s '$REPO/drive/package-lock.json' '$home/.local/share/do-no-work/drive/package-lock.json' && [ -f '$home/.local/share/do-no-work/drive/src/runtime-deps.mjs' ]"
  check "sourced lib installed beside the scripts" "[ -f '$home/.local/bin/team-lib.sh' ]"
  check "authority lib installed beside the scripts" "[ -f '$home/.local/bin/team-authority.sh' ]"
  check "team hooks find the lib at the path they source" "HOME='$home' bash -c '. \"\$HOME/.local/bin/team-lib.sh\" && type team_config_load >/dev/null'"
  check "install does not make sourced libs executable in the checkout" "[ -z \"\$(sourced_libs_executable)\" ]"
  check "CLAUDE.md from template" "grep -q '<NAME>' '$home/CLAUDE.md'"
  check "gitconfig.local written" "grep -q 'test@example.com' '$home/.gitconfig.local'"
  check "rc sources dotfiles"   "grep -qs 'dotfiles.sh' '$home/.bashrc' '$home/.bash_profile'"
  if [ "$mode" = --copy ]; then
    check "copy mode: no symlinks" "[ ! -L '$home/.gitconfig' ]"
    check "copy mode: the engine is a plain directory" "[ -d '$home/.local/share/do-no-work/drive' ] && [ ! -L '$home/.local/share/do-no-work/drive' ]"
  else
    check "link mode: symlinked"   "[ -L '$home/.gitconfig' ]"
    check "link mode: the engine is linked whole" "[ \"\$(readlink '$home/.local/share/do-no-work/drive')\" = '$REPO/drive' ]"
  fi
  HOME="$home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps $mode >/dev/null </dev/null
  check "rerun makes no backups" "[ ! -d '$home/.dotfiles-backup' ]"
  if [ "$(uname)" = Darwin ]; then check "zshrc sources dotfiles" "grep -q dotfiles.sh '$home/.zshrc'"; fi
  local rc dupes=0
  for rc in "$home/.bashrc" "$home/.bash_profile" "$home/.zshrc"; do
    [ -f "$rc" ] || continue
    [ "$(grep -c dotfiles.sh "$rc")" -eq 1 ] || dupes=1
  done
  check "idempotent rc line" "[ $dupes -eq 0 ]"
}

run_noident() {
  local home out
  home="$(mktemp -d)"
  out="$(HOME="$home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps </dev/null 2>&1)"
  echo "-- no identity, no TTY"
  check "rc wired without identity" "grep -qs 'dotfiles.sh' '$home/.bashrc' '$home/.bash_profile'"
  check "no gitconfig.local created" "[ ! -e '$home/.gitconfig.local' ]"
  check "identity hint printed" "grep -q 'no git identity' <<<'$out'"
  check "files still installed" "[ -e '$home/.claude/hooks/autonomy-gate.sh' ]"
}

run_tar_failure() {
  local kind="$1" home fake tmp rc=0
  home="$(mktemp -d)"; fake="$(mktemp -d)"; tmp="$(mktemp -d)"
  cat >"$fake/tar" <<TAREOF
#!/bin/bash
case "\$*" in *-${kind}f*) echo "tar: simulated failure" >&2; exit 1 ;; esac
exec "$(command -v tar)" "\$@"
TAREOF
  chmod +x "$fake/tar"
  PATH="$fake:$PATH" TMPDIR="$tmp" HOME="$home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps --copy >/dev/null 2>&1 </dev/null || rc=$?
  echo "-- copy mode: tar fails on $kind"
  check "tar $kind failure fails the install" "[ $rc -ne 0 ]"
  check "tar $kind failure leaves no dnw-copy file in TMPDIR" "[ -z \"\$(find '$tmp' -name 'dnw-copy.*')\" ]"
}

run_mode ""
run_mode --copy
run_tar_failure x
run_tar_failure c
run_noident
exit $fail
