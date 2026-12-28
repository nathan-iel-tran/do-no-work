#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNNER="$REPO/tests/run-all.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0
export DNW_HOST_SLOTS=0
unset DNW_SLOTS_HELD

ok() { echo "ok $1"; }
bad() { echo "FAIL $1" >&2; fail=1; }

left() { find "$1" -mindepth 1 -maxdepth 1 -name 'tmp.*' | wc -l | tr -d ' '; }

LEAKY="$T/leaky"
mkdir "$LEAKY"
printf '#!/bin/bash\nmktemp -d >/dev/null\nmktemp -d "${TMPDIR%%/}/tmp.XXXXXX" >/dev/null\nmktemp >/dev/null\n' >"$LEAKY/a_test.sh"
printf '#!/bin/bash\nd="$(mktemp -d)"\ntouch "$d/f"\nexit 1\n' >"$LEAKY/b_test.sh"

for jobs in 1 4; do
  scratch="$T/scratch$jobs"
  mkdir "$scratch"
  rc=0
  TMPDIR="$scratch" SUITE_DIR="$LEAKY" JOBS="$jobs" "$RUNNER" >/dev/null 2>&1 || rc=$?
  n="$(left "$scratch")"
  if [ "$n" = 0 ]; then ok "JOBS=$jobs leaves no tmp.* behind after suites that never clean up (rc=$rc)"; else bad "JOBS=$jobs left $n tmp.* entries in TMPDIR"; fi
done

KILLED="$T/killed"
mkdir "$KILLED"
printf '#!/bin/bash\nmktemp -d >/dev/null\nsleep 30\n' >"$KILLED/a_test.sh"
scratch="$T/scratch-killed"
mkdir "$scratch"
rc=0
TMPDIR="$scratch" SUITE_DIR="$KILLED" JOBS=1 TEST_TIMEOUT=1 "$RUNNER" >/dev/null 2>&1 || rc=$?
n="$(left "$scratch")"
if [ "$n" = 0 ]; then ok "a suite killed by TEST_TIMEOUT leaves no tmp.* behind"; else bad "timed-out suite left $n tmp.* entries"; fi

SHAPE="$T/shape"
mkdir "$SHAPE" "$T/shape-real"
ln -s "$T/shape-real" "$T/shape-link"
printf '#!/bin/bash\nprintf "%%s" "$TMPDIR" >"$OUT"\n' >"$SHAPE/a_test.sh"
for suffix in "" "/"; do
  rm -f "$T/shape.out"
  OUT="$T/shape.out" TMPDIR="$T/shape-link$suffix" SUITE_DIR="$SHAPE" JOBS=1 "$RUNNER" >/dev/null 2>&1 || true
  seen="$(cat "$T/shape.out")"
  case "$seen" in
    "$T/shape-link/t."*)
      case "$seen" in
        *//*) bad "suite TMPDIR for outer '$suffix' has a double slash: $seen" ;;
        *) if [ "${seen%/}" != "$seen" ] && [ -z "$suffix" ]; then bad "suite TMPDIR gained a trailing slash: $seen"; elif [ "${seen%/}" = "$seen" ] && [ -n "$suffix" ]; then bad "suite TMPDIR lost its trailing slash: $seen"; else ok "suite TMPDIR keeps the outer shape (outer suffix '$suffix')"; fi ;;
      esac ;;
    *) bad "suite TMPDIR is not under the outer symlinked TMPDIR: $seen" ;;
  esac
done

for sig in INT TERM; do
  STOP="$T/stop-$sig"
  mkdir "$STOP"
  printf '#!/bin/bash\nmktemp -d >/dev/null\ntouch "%s/started$$"\nsleep 20\nmkdir -p "$TMPDIR/late"\n' "$T" >"$STOP/a_test.sh"
  cp "$STOP/a_test.sh" "$STOP/b_test.sh"
  scratch="$T/scratch-stop-$sig"
  mkdir "$scratch"
  rm -f "$T"/started*
  TMPDIR="$scratch" SUITE_DIR="$STOP" JOBS=2 "$RUNNER" >/dev/null 2>&1 &
  pid=$!
  tries=0
  while [ "$(ls "$T" | grep -c '^started')" -lt 2 ] && [ "$tries" -lt 100 ]; do sleep 0.2; tries=$((tries + 1)); done
  kill -"$sig" "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  sleep 1
  n="$(find "$scratch" -mindepth 1 | wc -l | tr -d ' ')"
  if [ "$n" = 0 ]; then ok "SIG$sig to the runner stops the suites and leaves nothing in TMPDIR"; else bad "SIG$sig left $n entries in TMPDIR"; fi
done

REAL="$T/real"
mkdir "$REAL"
scratch="$T/scratch-real"
mkdir "$scratch"
rc=0
TMPDIR="$scratch" JOBS=4 "$RUNNER" --only 'go_check_test.sh,fleet_test.sh,merge_routes_test.sh,ci_wait_test.sh' >/dev/null 2>&1 || rc=$?
n="$(left "$scratch")"
if [ "$n" = 0 ]; then ok "real suites that mktemp leave no tmp.* behind (rc=$rc)"; else bad "real suites left $n tmp.* entries"; fi

exit "$fail"
