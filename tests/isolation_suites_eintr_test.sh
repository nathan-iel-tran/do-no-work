#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0
SUITES=1600
RUNS=4
mark="/claude/""hooks"

ok() { echo "ok $1"; }
bad() { echo "FAIL $1" >&2; fail=1; }

mkdir "$T/tests"
cp "$REPO/tests/isolation-suites.sh" "$T/tests/"
i=0
while [ "$i" -lt "$SUITES" ]; do
  printf '#!/bin/bash\n: %s\n' "$mark" >"$T/tests/suite_with_a_rather_long_name_number_${i}_padding_padding_test.sh"
  i=$((i + 1))
done

pids=""
for r in $(seq "$RUNS"); do
  (bash "$T/tests/isolation-suites.sh" --untimed 2>"$T/err.$r" | (sleep 1; wc -l | tr -d ' ' >"$T/count.$r")) &
  pids="$pids $!"
done
for p in $pids; do wait "$p" || true; done

for r in $(seq "$RUNS"); do
  if grep -q 'write error' "$T/err.$r"; then bad "run $r: $(head -1 "$T/err.$r")"; continue; fi
  got="$(cat "$T/count.$r" 2>/dev/null || echo missing)"
  if [ "$got" != "$SUITES" ]; then bad "run $r listed $got of $SUITES suites: $(head -3 "$T/err.$r")"; continue; fi
  ok "run $r listed all $SUITES suites to a slow reader with no write error"
done

exit "$fail"
