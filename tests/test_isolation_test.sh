#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

suites=$(cd "$REPO" && grep -lF '/claude/hooks' tests/*_test.sh | grep -v '^tests/test_isolation_test.sh$')

for f in $suites; do
  s=$(basename "$f" _test.sh)
  home="$tmp/$s-home"
  mkdir -p "$home"
  rc=0
  (cd "$REPO" && env -u CLAUDE_GUARD_LOG HOME="$home" bash "$REPO/$f" </dev/null >"$tmp/$s.out" 2>&1) || rc=$?
  check "$s passes under a fresh HOME" "[ $rc = 0 ]"
  check "$s leaves no guard log under a fresh HOME" "[ ! -e '$home/.claude/guard-log.jsonl' ]"
  [ "$rc" = 0 ] || tail -5 "$tmp/$s.out"
done
exit $fail
