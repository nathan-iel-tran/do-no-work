#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
out=""
rc=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
has() { grep -Eq -- "$1" <<<"$out"; }
skip_or_fail() {
  if [ -n "${CI:-}" ]; then
    echo "FAIL drive doctor: $1"
    exit 1
  fi
  echo "SKIP drive doctor: $1"
  exit 0
}

drive() { rc=0; out="$(env DNW_DRIVE_ENGINE="$REPO/drive" "$@" "$REPO/bin/dnw-drive" doctor 2>&1)" || rc=$?; }

echo "-- the doctor's own logic (plain node, no runtime)"
if command -v node >/dev/null 2>&1 && node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 22 || (a === 22 && b >= 12) ? 0 : 1)'; then
  rc=0
  out="$(node --test "$REPO/drive/test/doctor.test.mjs" 2>&1)" || rc=$?
  check "node:test suite for doctor.mjs passes" "[ $rc -eq 0 ]"
  [ "$rc" -eq 0 ] || printf '%s\n' "$out" | tail -40
else
  skip_or_fail "node 22.12 or later is needed for the doctor's unit tests"
fi

echo "-- the real runtime"
drive
if [ "$rc" -eq 2 ] && has 'runtime missing for this engine'; then
  skip_or_fail "no runtime (run dnw-drive setup)"
fi
want="$(jq -r '.dependencies.playwright' "$REPO/drive/package.json")"
check "doctor exits 0" "[ $rc -eq 0 ]"
check "node line" "has '^ok +node +[0-9]+\\.[0-9]+'"
check "key line" "has '^ok +runtime +[0-9a-f]{16}\$'"
check "playwright line has the pinned version" "has '^ok +playwright +$want\$'"
check "browser line" "has '^(ok|warn) +browser +'"
check "launch line" "has '^ok +launch +headless\$'"
check "webgl line names SwiftShader" "has '^ok +webgl +.*SwiftShader'"
[ "$rc" -eq 0 ] || printf '%s\n' "$out"

echo "-- failure paths with a real Playwright"
fake="$(mktemp -d)"
trap 'rm -rf "$fake"' EXIT
printf '#!/bin/sh\necho "error while loading shared libraries: libnss3.so: cannot open shared object file: No such file or directory" >&2\nexit 127\n' > "$fake/chrome"
chmod +x "$fake/chrome"
drive DNW_DRIVE_CHROME="$fake/chrome"
check "a browser that cannot load libraries fails the launch" "[ $rc -eq 1 ] && has '^fail +launch ' && has 'missing system libraries: libnss3\\.so'"
check "it never suggests sudo" "! has 'sudo|with-deps'"
drive DNW_DRIVE_CHROME="$fake/does-not-exist"
check "a missing DNW_DRIVE_CHROME fails the launch" "[ $rc -eq 1 ] && has '^fail +launch '"
exit "$fail"
