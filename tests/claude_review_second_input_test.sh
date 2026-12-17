#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/scripts/claude-review-second-input.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0

eq() {
  if [ "$3" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (expected: $2, got: $3)"
    fail=1
  fi
}
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

sha_of() {
  if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1; else shasum -a 256 < "$1" | cut -d' ' -f1; fi
}

PLAN="$work/plan.json"
cat > "$PLAN" <<'JSON'
{"schema":1,"repo":"o/r","pr":7,"head_sha":"1111111111111111111111111111111111111111","mode":"shadow",
 "chunks":[{"id":"c1","path":"a.ts"},{"id":"c2","path":"a.ts"},{"id":"c3","path":"b.ts"},{"id":"c4","path":"c.ts"}],
 "batches":[{"id":"b1","chunks":["c1","c2"],"max_turns":16},{"id":"b2","chunks":["c3","c4"],"max_turns":16}]}
JSON
DIGEST=$(sha_of "$PLAN")

run() {
  local batch="$1"
  shift
  rm -rf "$work/in"
  mkdir "$work/in"
  env PLAN_FILE="$PLAN" PLAN_DIGEST="$DIGEST" INPUT_DIR="$work/in" "$@" bash "$SCRIPT" "$batch" > "$work/out" 2>&1
  RC=$?
}
files_in() { find "$work/in" -mindepth 1 -exec basename {} \; | tr '\n' ' '; }

bash "$SCRIPT" --help > "$work/help" 2>&1
eq "--help exits 0" 0 "$?"
check "--help prints usage" "grep -q 'Usage: claude-review-second-input.sh' '$work/help'"

run b1
eq "valid batch exits 0" 0 "$RC"
eq "valid batch writes the chunk ids one per line" $'c1\nc2' "$(cat "$work/in/second-check-chunks.txt")"
eq "valid batch writes only that file" "second-check-chunks.txt " "$(files_in)"
eq "valid batch prints nothing" "" "$(cat "$work/out")"
run b2
eq "second batch writes its own ids" $'c3\nc4' "$(cat "$work/in/second-check-chunks.txt")"

run b1 PLAN_DIGEST=0000000000000000000000000000000000000000000000000000000000000000
eq "digest mismatch exits 1" 1 "$RC"
eq "digest mismatch writes nothing" "" "$(files_in)"
check "digest mismatch says why" "grep -q 'digest' '$work/out'"

run b1 PLAN_DIGEST=
eq "empty digest exits 1" 1 "$RC"
eq "empty digest writes nothing" "" "$(files_in)"

run b9
eq "unknown batch exits 1" 1 "$RC"
eq "unknown batch writes nothing" "" "$(files_in)"
check "unknown batch names it" "grep -q 'b9' '$work/out'"

run 'b1;id'
eq "a batch id with shell characters exits 1" 1 "$RC"

rm -rf "$work/in"
mkdir "$work/in"
echo keep > "$work/in/second-check-chunks.txt"
env PLAN_FILE="$PLAN" PLAN_DIGEST="$DIGEST" INPUT_DIR="$work/in" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "an existing target file is refused" 1 "$?"
eq "an existing target file is left alone" keep "$(cat "$work/in/second-check-chunks.txt")"

rm -rf "$work/in"
mkdir "$work/in"
ln -s "$work/elsewhere" "$work/in/second-check-chunks.txt"
env PLAN_FILE="$PLAN" PLAN_DIGEST="$DIGEST" INPUT_DIR="$work/in" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "a symlink at the target is refused" 1 "$?"
check "a symlink at the target is not written through" "[ ! -e '$work/elsewhere' ]"

env PLAN_FILE="$PLAN" PLAN_DIGEST="$DIGEST" INPUT_DIR="$work/missing" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "a missing input dir exits 1" 1 "$?"

env PLAN_FILE="$work/nope.json" PLAN_DIGEST="$DIGEST" INPUT_DIR="$work/in" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "a missing plan exits 1" 1 "$?"

BAD="$work/bad.json"
sed 's/"c2"\]/"c2;id"]/' "$PLAN" > "$BAD"
rm -rf "$work/in"
mkdir "$work/in"
env PLAN_FILE="$BAD" PLAN_DIGEST="$(sha_of "$BAD")" INPUT_DIR="$work/in" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "a chunk id that is not c<number> exits 1" 1 "$?"
eq "a chunk id that is not c<number> writes nothing" "" "$(files_in)"

env PLAN_FILE="$PLAN" INPUT_DIR="$work/in" bash "$SCRIPT" b1 > "$work/out" 2>&1
eq "no PLAN_DIGEST exits 1" 1 "$?"

bash "$SCRIPT" > "$work/out" 2>&1
eq "no batch id exits 2" 2 "$?"

exit "$fail"
