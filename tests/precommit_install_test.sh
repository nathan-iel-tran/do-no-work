#!/bin/bash
# Runs precommit-install against temp repos with a fake pre-commit on PATH.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/precommit-install.sh"
fail=0
tmp="$(mktemp -d)"
export HOME="$tmp/home"
mkdir -p "$HOME" "$tmp/bin"
export CLAUDE_STOP_GATE_OWNERS="me"

cat > "$tmp/bin/pre-commit" <<'FAKE'
#!/bin/bash
echo "$*" >> "$FAKE_LOG"
[ "${FAKE_FAIL:-}" = 1 ] && { echo "boom: cannot install"; exit 3; }
hooks="$(git rev-parse --path-format=absolute --git-common-dir)/hooks"
mkdir -p "$hooks"
while [ $# -gt 0 ]; do
  [ "$1" = "--hook-type" ] && { shift; touch "$hooks/$1"; }
  shift
done
[ -e "$hooks/pre-commit" ] || touch "$hooks/pre-commit"
FAKE
chmod +x "$tmp/bin/pre-commit"
export FAKE_LOG="$tmp/fake.log"
BASEPATH="$PATH"
export PATH="$tmp/bin:$BASEPATH"

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

mkrepo() {
  git init -q "$1"
  git -C "$1" remote add origin "git@github.com:${2:-me}/r.git"
  [ -n "${3:-}" ] && printf '%b' "$3" > "$1/.pre-commit-config.yaml"
  rm -f "$1"/.git/hooks/*.sample
  return 0
}

run() {
  jq -n --arg d "$1" '{cwd:$d}' | bash "$HOOK" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext // empty'
}

has() { case "$2" in *$3*) pass "$1" ;; *) bad "$1: got '$2'" ;; esac; }
calls() { if [ -f "$FAKE_LOG" ]; then wc -l < "$FAKE_LOG" | tr -d ' '; else echo 0; fi; }

mkrepo "$tmp/a" me 'repos: []\n'
out="$(run "$tmp/a")"
has "missing pre-commit hook installs" "$out" 'installed git hook(s) (pre-commit)'
[ -e "$tmp/a/.git/hooks/pre-commit" ] && pass "hook file exists" || bad "hook file missing"
before="$(calls)"
out="$(run "$tmp/a")"
[ -z "$out" ] && [ "$(calls)" = "$before" ] && pass "nothing missing: silent, pre-commit not run" || bad "reran or spoke: '$out'"

mkrepo "$tmp/b" me 'default_install_hook_types: [pre-commit, commit-msg]\nrepos: []\n'
touch "$tmp/b/.git/hooks/pre-commit"
out="$(run "$tmp/b")"
has "inline list: missing commit-msg installs" "$out" 'commit-msg'
[ -e "$tmp/b/.git/hooks/commit-msg" ] && pass "commit-msg file exists" || bad "commit-msg missing"
grep -q -- '--hook-type commit-msg' "$FAKE_LOG" && grep -q -- '--hook-type pre-commit' "$FAKE_LOG" && pass "passes every hook type" || bad "hook types not passed"

mkrepo "$tmp/c" me 'default_install_hook_types:\n  - pre-commit\n  - pre-push\nrepos: []\n'
touch "$tmp/c/.git/hooks/pre-commit"
out="$(run "$tmp/c")"
has "block list: missing pre-push installs" "$out" 'pre-push'

mkrepo "$tmp/d" other 'repos: []\n'
out="$(run "$tmp/d")"
[ -z "$out" ] && [ ! -e "$tmp/d/.git/hooks/pre-commit" ] && pass "untrusted owner skipped" || bad "untrusted owner ran: '$out'"

mkrepo "$tmp/e" me
[ -z "$(run "$tmp/e")" ] && pass "no config: silent" || bad "no config spoke"

mkdir -p "$tmp/plain"
[ -z "$(run "$tmp/plain")" ] && pass "not a repo: silent" || bad "non-repo spoke"

mkrepo "$tmp/f" me 'repos: []\n'
mkdir -p "$tmp/nopc"
for t in bash jq git awk tr sed cat dirname head tail grep wc; do ln -sf "$(type -P "$t")" "$tmp/nopc/$t"; done
out="$(PATH="$tmp/nopc" run "$tmp/f")"
has "no pre-commit on PATH is reported" "$out" 'pre-commit is not on PATH'
[ ! -e "$tmp/f/.git/hooks/pre-commit" ] && pass "nothing installed without pre-commit" || bad "installed without pre-commit"

mkrepo "$tmp/g" me 'repos: []\n'
out="$(FAKE_FAIL=1 run "$tmp/g")"
has "install failure reported with exit code" "$out" 'failed in'
has "install failure carries output" "$out" 'boom: cannot install'

mkrepo "$tmp/h" me 'repos: []\n'
git -C "$tmp/h" add .pre-commit-config.yaml
git -C "$tmp/h" -c user.name=t -c user.email=t@t commit -q -m init
git -C "$tmp/h" worktree add -q "$tmp/h-wt" -b wt
out="$(run "$tmp/h-wt")"
has "worktree installs into the common dir" "$out" 'installed'
[ -e "$tmp/h/.git/hooks/pre-commit" ] && pass "common dir hook exists" || bad "common dir hook missing"
before="$(calls)"
[ -z "$(run "$tmp/h")" ] && [ "$(calls)" = "$before" ] && pass "primary then sees it installed" || bad "primary reran"

exit $fail
