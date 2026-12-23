#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin"
cat > "$TMP/bin/gh" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >> "$GH_LOG"
case "$1 $2" in
  "pr view") [ -z "${GH_VIEW_FAIL:-}" ] || exit 1; printf '%s\n' "$HEAD_SHA" ;;
  "pr comment") [ -z "${GH_COMMENT_FAIL:-}" ] || exit 1; cat > "$TMP_DIR/comment" ;;
  api*) [ -z "${GH_API_FAIL:-}" ] || exit 1 ;;
esac
exit 0
FAKE
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH" TMP_DIR="$TMP" GH_LOG="$TMP/gh.log"
HEAD=0123456789abcdef0123456789abcdef01234567
OLD=ffffffffffffffffffffffffffffffffffffffff
export HEAD_SHA=$HEAD
RP="$REPO/bin/review-pass"

run() { : > "$GH_LOG"; rm -f "$TMP/comment"; rc=0; "$RP" "$@" > "$TMP/out" 2> "$TMP/err" || rc=$?; }
verdict() { printf '%b' "$1" > "$TMP/v.md"; }

echo "-- PASS on the current head"
verdict 'Looked fine.\nVERDICT: PASS\n'
run o/r 5 $HEAD "$TMP/v.md"
check "exit 0" "[ $rc -eq 0 ]"
check "posts a success status on the sha" "grep -q \"api repos/o/r/statuses/$HEAD .*state=success\" '$GH_LOG' && grep -q 'context=independent-review' '$GH_LOG'"
check "posts the verdict as a PR comment" "grep -q 'VERDICT: PASS' '$TMP/comment' && grep -q 'Looked fine' '$TMP/comment'"
check "only success is ever posted" "! grep -qE 'state=(failure|error|pending)' '$GH_LOG'"

echo "-- BLOCK"
verdict 'Bug on line 3.\nVERDICT: BLOCK\n'
run o/r 5 $HEAD "$TMP/v.md"
check "exit 1" "[ $rc -eq 1 ]"
check "nothing posted" "! grep -qE 'api|comment' '$GH_LOG'"

echo "-- last verdict wins"
verdict 'VERDICT: PASS\nthen found more\nVERDICT: BLOCK\n'
run o/r 5 $HEAD "$TMP/v.md"
check "PASS then BLOCK refuses" "[ $rc -eq 1 ] && ! grep -qE 'api|comment' '$GH_LOG'"
verdict 'VERDICT: BLOCK\nre-reviewed\nVERDICT: PASS\n'
run o/r 5 $HEAD "$TMP/v.md"
check "BLOCK then PASS posts" "[ $rc -eq 0 ]"

echo "-- no verdict line"
verdict 'looks good to me\n'
run o/r 5 $HEAD "$TMP/v.md"
check "refuses and posts nothing" "[ $rc -eq 1 ] && ! grep -qE 'api|comment' '$GH_LOG'"
verdict 'I would say VERDICT: PASS maybe\n'
run o/r 5 $HEAD "$TMP/v.md"
check "a verdict mid-sentence does not count" "[ $rc -eq 1 ]"

for bad in 'VERDICT PASS' ' VERDICT: PASS' 'VERDICT: PASS ' 'VERDICT:PASS' 'verdict: PASS' 'VERDICT: PASS maybe'; do
  verdict "$bad\n"
  run o/r 5 $HEAD "$TMP/v.md"
  check "refuses the form '$bad'" "[ $rc -eq 1 ] && ! grep -qE 'api|comment' '$GH_LOG'"
done
verdict 'VERDICT: PASS\nVERDICT PASS\n'
run o/r 5 $HEAD "$TMP/v.md"
check "a later malformed verdict line refuses" "[ $rc -eq 1 ]"

echo "-- stale sha"
verdict 'VERDICT: PASS\n'
run o/r 5 $OLD "$TMP/v.md"
check "exit 1" "[ $rc -eq 1 ]"
check "nothing posted" "! grep -qE 'api|comment' '$GH_LOG'"
check "says why" "grep -q 'head' '$TMP/err'"
run o/r 5 0123456 "$TMP/v.md"
check "an abbreviated sha is refused" "[ $rc -eq 2 ]"

echo "-- usage and failures"
run o/r 5 $HEAD
check "missing arg exits 2" "[ $rc -eq 2 ]"
run o/r x $HEAD "$TMP/v.md"
check "non-numeric PR exits 2" "[ $rc -eq 2 ]"
run o/r 5 $HEAD "$TMP/missing.md"
check "missing verdict file exits 2" "[ $rc -eq 2 ]"
GH_VIEW_FAIL=1 run o/r 5 $HEAD "$TMP/v.md"
check "head lookup failure exits 2, nothing posted" "[ $rc -eq 2 ] && ! grep -qE 'api|comment' '$GH_LOG'"
GH_COMMENT_FAIL=1 run o/r 5 $HEAD "$TMP/v.md"
check "comment failure exits 2 and posts no status" "[ $rc -eq 2 ] && ! grep -q 'api' '$GH_LOG'"
GH_API_FAIL=1 run o/r 5 $HEAD "$TMP/v.md"
check "status failure exits 2" "[ $rc -eq 2 ]"

[ "$fail" -eq 0 ]
