#!/bin/bash
# Sourced by the test_isolation*_test.sh shards. Runs a share of the covered hook suites under an empty HOME
# with CLAUDE_GUARD_LOG unset, and checks that each passes and leaves no guard log behind.
# Shard K of N runs the untimed suites whose position is K-1 modulo N, two at a time; shard 2 then runs the
# timed suites one by one, so a wall-clock budget is not measured against its own batch.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO_TMP=""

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
  local shard="$1" shards f i=0 suites="" timed="" jobs_max="${ISOLATION_JOBS:-2}"
  ISO_TMP="$(mktemp -d)"
  ISO_FAIL=0
  trap 'rm -rf "$ISO_TMP"' EXIT
  shards="$(bash "$REPO/tests/isolation-suites.sh" --shard-count)"
  while IFS= read -r f; do
    if [ $((i % shards)) -eq $((shard - 1)) ]; then suites="$suites $f"; fi
    i=$((i + 1))
  done < <(bash "$REPO/tests/isolation-suites.sh" --untimed)
  if [ "$shard" -eq 2 ]; then timed="$(bash "$REPO/tests/isolation-suites.sh" --timed)"; fi

  for f in $suites; do
    while [ "$(jobs -rp | wc -l)" -ge "$jobs_max" ]; do sleep 0.2; done
    iso_run_one "$f" &
  done
  wait
  for f in $timed; do iso_run_one "$f"; done
  for f in $suites $timed; do iso_report "$f"; done
  return "$ISO_FAIL"
}
