#!/bin/bash
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO_TMP=""
ISO_FAIL=0

iso_run_one() {
  local f="$1" s home rc=0
  s=$(basename "$f" _test.sh)
  home="$ISO_TMP/$s-home"
  mkdir -p "$home"
  (cd "$REPO" && env -u CLAUDE_GUARD_LOG HOME="$home" bash "$REPO/$f" </dev/null >"$ISO_TMP/$s.out" 2>&1) || rc=$?
  echo "$rc" >"$ISO_TMP/$s.rc"
}

iso_report() {
  local f="$1" s home rc
  s=$(basename "$f" _test.sh)
  home="$ISO_TMP/$s-home"
  rc=$(cat "$ISO_TMP/$s.rc")
  if [ "$rc" = 0 ]; then echo "ok   $s passes under a fresh HOME"; else echo "FAIL $s passes under a fresh HOME"; ISO_FAIL=1; fi
  if [ ! -e "$home/.claude/guard-log.jsonl" ]; then echo "ok   $s leaves no guard log under a fresh HOME"; else echo "FAIL $s leaves no guard log under a fresh HOME"; ISO_FAIL=1; fi
  [ "$rc" = 0 ] || tail -5 "$ISO_TMP/$s.out"
}

iso_main() {
  local shard="$1" f suites timed="" jobs_max="${ISOLATION_JOBS:-2}"
  ISO_TMP="$(mktemp -d)"
  ISO_FAIL=0
  trap 'rm -rf "$ISO_TMP"' EXIT
  suites="$(bash "$REPO/tests/isolation-suites.sh" --shard "$shard")"
  if [ "$shard" = "$(bash "$REPO/tests/isolation-suites.sh" --timed-shard)" ]; then
    timed="$(bash "$REPO/tests/isolation-suites.sh" --timed)"
  fi
  for f in $suites; do
    while [ "$(jobs -rp | wc -l)" -ge "$jobs_max" ]; do sleep 0.2; done
    iso_run_one "$f" &
  done
  wait
  for f in $timed; do iso_run_one "$f"; done
  for f in $suites $timed; do iso_report "$f"; done
  return "$ISO_FAIL"
}
