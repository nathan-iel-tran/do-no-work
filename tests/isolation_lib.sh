#!/bin/bash
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO_TMP=""
ISO_FAIL=0
ISO_NPM_CACHE="${npm_config_cache:-$HOME/.npm}"

iso_run_one() {
  local f="$1" s home path rc=0 t0
  s=$(basename "$f" _test.sh)
  home="$ISO_TMP/$s-home"
  mkdir -p "$home"
  case "$f" in /*) path="$f" ;; *) path="$REPO/$f" ;; esac
  t0=$(date +%s)
  (cd "$REPO" && env -u CLAUDE_GUARD_LOG HOME="$home" npm_config_cache="$ISO_NPM_CACHE" bash "$path" </dev/null >"$ISO_TMP/$s.out" 2>&1) || rc=$?
  echo "$rc" >"$ISO_TMP/$s.rc"
  echo $(($(date +%s) - t0)) >"$ISO_TMP/$s.sec"
}

iso_report() {
  local f="$1" s home rc
  s=$(basename "$f" _test.sh)
  home="$ISO_TMP/$s-home"
  rc=$(cat "$ISO_TMP/$s.rc")
  echo "time $s $(cat "$ISO_TMP/$s.sec")s"
  if [ "$rc" = 0 ]; then echo "ok   $s passes under a fresh HOME"; else echo "FAIL $s passes under a fresh HOME"; ISO_FAIL=1; fi
  if [ ! -e "$home/.claude/guard-log.jsonl" ]; then echo "ok   $s leaves no guard log under a fresh HOME"; else echo "FAIL $s leaves no guard log under a fresh HOME"; ISO_FAIL=1; fi
  if [ "$rc" != 0 ]; then
    grep -E '^FAIL' "$ISO_TMP/$s.out" | sed "s/^/failed $s: /" || true
    tail -5 "$ISO_TMP/$s.out"
  fi
  grep -E '^skip' "$ISO_TMP/$s.out" | sed "s/^/note $s: /" || true
  if [ -n "${ISOLATION_LOG_DIR:-}" ]; then
    mkdir -p "$ISOLATION_LOG_DIR" && cp "$ISO_TMP/$s.out" "$ISOLATION_LOG_DIR/$s.out"
  fi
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
