#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/fakebin"
SLEEPLOG="$TMP/sleeps"
export SLEEPLOG
: >"$SLEEPLOG"
stub_install "$TMP/fakebin" sleep <<'FAKE'
#!/bin/bash
echo "$1" >>"$SLEEPLOG"
exec /bin/sleep "$@"
FAKE
PATH="$TMP/fakebin:$PATH"

for fn in alive tree_pids kill_tree; do
  eval "$(awk -v start="$fn() {" '$0 == start { p = 1 } p { print } p && $0 == "}" { exit }' "$REPO/bin/dnw-verify")"
done

total_sleep() { awk '{ s += $1 } END { printf "%s", s + 0 }' "$SLEEPLOG"; }

(/bin/sleep 30 &
  wait) &
victim=$!
/bin/sleep 0.2
: >"$SLEEPLOG"
kill_tree "$victim"
wait "$victim" 2>/dev/null || true
check "a TERM-able tree is gone after kill_tree" bash -c '! kill -0 "$1" 2>/dev/null' _ "$victim"
check "a TERM-able tree costs under 0.1 s of polling" awk -v s="$(total_sleep)" 'BEGIN { exit !(s < 0.1) }'

stubborn="$TMP/stubborn.sh"
printf '#!/bin/bash\ntrap "" TERM\nwhile :; do /bin/sleep 0.05; done\n' >"$stubborn"
chmod +x "$stubborn"
"$stubborn" &
hog=$!
/bin/sleep 0.3
started=$(date +%s)
kill_tree "$hog"
elapsed=$(($(date +%s) - started))
wait "$hog" 2>/dev/null || true
check "a tree ignoring TERM is killed" bash -c '! kill -0 "$1" 2>/dev/null' _ "$hog"
check "the TERM grace stays about 2 s" test "$elapsed" -ge 1

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]
