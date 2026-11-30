#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

SUITES="block_secrets research_hooks hooks worktree_guard guard_log"

for s in $SUITES; do
  home="$tmp/$s-home"
  mkdir -p "$home"
  (cd "$REPO" && env -u CLAUDE_GUARD_LOG HOME="$home" bash "$REPO/tests/${s}_test.sh" </dev/null >"$tmp/$s.out" 2>&1) || true
  check "$s leaves no guard log under a fresh HOME" "[ ! -e '$home/.claude/guard-log.jsonl' ]"
done

for f in $(cd "$REPO" && grep -lF '$REPO/claude/hooks' tests/*_test.sh); do
  check "$f isolates the guard log (CLAUDE_GUARD_LOG or HOME)" "grep -qE 'CLAUDE_GUARD_LOG|HOME=' '$REPO/$f'"
done
exit $fail
