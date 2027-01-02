#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/stop-gate.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" TMPDIR="$tmp/tmp" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$HOME" "$TMPDIR" "$tmp/shims"
unset XDG_RUNTIME_DIR CLAUDE_STOP_GATE_CMD CLAUDE_STOP_GATE_OWNERS CLAUDE_STOP_GATE_TIMEOUT

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
expect() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1 (got: $2 / want: $3)"; fi; }

LIMIT_LOG="$tmp/limit.log"
export LIMIT_LOG
{
  echo '#!/bin/bash'
  echo 'echo "$3" >> "$LIMIT_LOG"'
  echo 'exit 0'
} > "$tmp/shims/perl"
chmod 755 "$tmp/shims/perl"

repo="$tmp/repo"
mkdir -p "$repo"
git init -q "$repo"
echo a > "$repo/a.txt"
repo="$(cd "$repo" && git rev-parse --show-toplevel)"
input=$(printf '{"session_id":"t1","cwd":"%s"}' "$repo")

limit_used() {
  rm -f "$TMPDIR"/claude-stop-gate-*
  : > "$LIMIT_LOG"
  printf '%s' "$input" | env PATH="$tmp/shims:$PATH" CLAUDE_STOP_GATE_CMD=true "$@" bash "$HOOK" > /dev/null 2>&1
  cat "$LIMIT_LOG"
}

expect "default timeout is 300 s" "$(limit_used)" 300
expect "CLAUDE_STOP_GATE_TIMEOUT overrides the default" "$(limit_used CLAUDE_STOP_GATE_TIMEOUT=45)" 45

exit "$fail"
