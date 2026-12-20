#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

suites=$(cd "$REPO" && grep -lF '/claude/hooks' tests/*_test.sh | grep -v '^tests/test_isolation_test.sh$')

run_one() {
  local f="$1" s home rc=0
  s=$(basename "$f" _test.sh)
  home="$tmp/$s-home"
  mkdir -p "$home"
  (cd "$REPO" && env -u CLAUDE_GUARD_LOG HOME="$home" bash "$REPO/$f" </dev/null >"$tmp/$s.out" 2>&1) || rc=$?
  echo "$rc" >"$tmp/$s.rc"
}

# shellcheck disable=SC2086 # $suites is a newline list of repo-relative paths with no spaces
timed=$(cd "$REPO" && grep -lF 'want under' $suites || true)
jobs_max="${ISOLATION_JOBS:-4}"
for f in $suites; do
  if grep -qxF "$f" <<<"$timed"; then continue; fi
  while [ "$(jobs -rp | wc -l)" -ge "$jobs_max" ]; do sleep 0.2; done
  run_one "$f" &
done
wait
for f in $timed; do run_one "$f"; done

for f in $suites; do
  s=$(basename "$f" _test.sh)
  home="$tmp/$s-home"
  rc=$(cat "$tmp/$s.rc")
  check "$s passes under a fresh HOME" "[ $rc = 0 ]"
  check "$s leaves no guard log under a fresh HOME" "[ ! -e '$home/.claude/guard-log.jsonl' ]"
  [ "$rc" = 0 ] || tail -5 "$tmp/$s.out"
done
exit $fail
