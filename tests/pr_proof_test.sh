#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PP="$REPO/bin/pr-proof"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
GIT="$TMP/repo"
mkdir -p "$GIT"
git -C "$GIT" init -q
git -C "$GIT" config user.email t@example.com
git -C "$GIT" config user.name t
git -C "$GIT" commit -q --allow-empty -m init
SHA="$(git -C "$GIT" rev-parse --short=12 HEAD)"

run() {
  rc=0
  out="$("$PP" -C "$GIT" "$@" 2>"$TMP/err")" || rc=$?
}

run -- bash -c 'printf "ok   a\nok   b\nok   c\nFAIL d\n"; exit 1'
check "suite lines: summary line" '[ "$(printf "%s\n" "$out" | head -n 1)" = "3 ok, 1 FAIL, exit 1, head $SHA" ]'
check "suite lines: exits with the command status" '[ "$rc" = 1 ]'
check "suite lines: details block with the summary label" 'printf "%s\n" "$out" | grep -qxF "<summary>Full output</summary>"'
check "suite lines: opens and closes details" '[ "$(printf "%s\n" "$out" | grep -cE "^</?details>$")" = 2 ]'
check "suite lines: command is the first line of the fence" 'printf "%s\n" "$out" | grep -qF "$ bash -c "'
check "suite lines: footer repeats the summary inside the fence" 'printf "%s\n" "$out" | grep -qxF "pr-proof: 3 ok, 1 FAIL, exit 1, head $SHA"'

run -- bash -c 'printf "ok   a\nok   b\n"'
check "all ok: exit 0" '[ "$rc" = 0 ]'
check "all ok: summary" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "collected 6 items\n\n=== 5 passed, 1 failed in 0.20s ===\n"; exit 1'
check "pytest summary" '[ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "5 passed in 0.10s\n"'
check "pytest quiet summary, no failures" '[ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "Tests:       1 failed, 5 passed, 6 total\nTime: 1s\n"; exit 1'
check "jest summary" '[ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "ok   inner1\nok   inner2\nok   inner3\n\nname    result seconds\na_test.sh  pass   3\nb_test.sh  pass   4\nc_test.sh  FAIL   5\nd_test.sh  skip   0\ne_test.sh  covered 0\n"; exit 1'
check "run-all table wins over inner lines; skip ignored, covered counts" '[ "$(printf "%s\n" "$out" | head -n 1)" = "3 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "ℹ tests 21\nℹ suites 0\nℹ pass 21\nℹ fail 0\nℹ cancelled 0\nℹ skipped 0\n"; printf "ℹ tests 4\nℹ pass 3\nℹ fail 1\nℹ duration_ms 90\n"; exit 1'
check "node:test blocks are summed across files" '[ "$(printf "%s\n" "$out" | head -n 1)" = "24 ok, 1 FAIL, exit 1, head $SHA" ]'

UTF8_LOCALE=""
for want in C.UTF-8 en_US.UTF-8; do
  if locale -a 2>/dev/null | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/' | grep -qxF "$(printf '%s' "$want" | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/')"; then
    UTF8_LOCALE="$want"
    break
  fi
done
if [ -n "$UTF8_LOCALE" ]; then
  echo "info locale tests use $UTF8_LOCALE"
  out="$(LC_ALL=$UTF8_LOCALE "$PP" -C "$GIT" -- printf 'ok %s\n' ℹ 2>/dev/null)"
  check "a non-ASCII argument is shown as bytes, whatever the locale" 'printf "%s\n" "$out" | grep -qF "\$ printf ok\\ %s\\\\n \$'"'"'\\342\\204\\271'"'"'"'
  rc=0
  out="$(LC_ALL=$UTF8_LOCALE "$PP" -C "$GIT" -- bash -c 'printf "ok a\n\377\376 ok\nok b\n"' 2>"$TMP/err")" || rc=$?
  check "invalid UTF-8 output is counted in a UTF-8 locale" '[ "$rc" = 0 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'
else
  echo "skip no UTF-8 locale available (C.UTF-8, en_US.UTF-8); locale tests not run"
fi

run -- bash -c 'printf "ok 1 - a\nnot ok 2 - b\n# tests 2\n# pass 1\n# fail 1\n# cancelled 0\n"; exit 1'
check "node:test TAP totals count the failure" '[ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "Results: 29 passed, 0 failed\n"'
check "Results line" '[ "$(printf "%s\n" "$out" | head -n 1)" = "29 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "Results: 5 passed, 1 failed\nResults: 2 passed, 0 failed\n"; exit 1'
check "Results lines are summed" '[ "$(printf "%s\n" "$out" | head -n 1)" = "7 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "ok   a\nok   b\nok   c\nℹ pass 9\nℹ fail 0\nResults: 4 passed, 0 failed\n"'
check "node:test summary wins over Results and ok lines" '[ "$(printf "%s\n" "$out" | head -n 1)" = "9 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "ok   a\nok   b\nResults: 4 passed, 1 failed\n"; exit 1'
check "Results wins over ok lines" '[ "$(printf "%s\n" "$out" | head -n 1)" = "4 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "ℹ pass 9\nℹ fail 0\n5 passed in 0.10s\n"'
check "pytest summary wins over node:test" '[ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nPASS: b\nPASS: c\n"'
check "PASS: lines count" '[ "$(printf "%s\n" "$out" | head -n 1)" = "3 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nFAIL: b\nPASS: c\n"; exit 1'
check "FAIL: line is a failure" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nok   b\nFAIL c\nFAIL: d\n"; exit 1'
check "PASS: and ok lines add up" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 2 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "125 passed, 0 failed\n"'
check "bare N passed, M failed summary" '[ "$(printf "%s\n" "$out" | head -n 1)" = "125 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "120 passed, 5 failed\n"; exit 1'
check "bare summary failure is reported" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "120 ok, 5 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nPASS: b\n\n2 passed, 0 failed\n"'
check "per-test PASS: lines and a summary are not counted twice" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nFAIL: b\n\n1 passed, 1 failed\n"; exit 1'
check "per-test lines and a failing summary are not counted twice" '[ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nFAIL: b\n\n2 passed, 0 failed\n"'
check "a FAIL: line the summary missed still fails" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS:a\nPASS:b\n"'
check "PASS: with no space counts as a pass" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nPASS: b\nPASS: 2\nFAIL: 0\n"'
check "totals-style PASS: N and FAIL: N lines are not test lines" '[ "$rc" = 0 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nPASS: 1\nFAIL: 3\n"'
check "a numbered FAIL: N line is a failure, exit 0 or not" '[ "$rc" = 1 ] && ! printf "%s\n" "$out" | head -n 1 | grep -q ", 0 FAIL,"'

run -- bash -c 'printf "ok   setup\nFAIL: 2\n"'
check "FAIL: N after an ok line is a failure" '[ "$rc" = 1 ] && ! printf "%s\n" "$out" | head -n 1 | grep -q ", 0 FAIL,"'

run -- bash -c 'printf "FAIL: 2\n2 passed, 0 failed\n"'
check "FAIL: N before a passing summary is a failure" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "ℹ pass 9\nℹ fail 0\nPASS: a\nFAIL: b\n"'
check "node summary does not hide a FAIL: line; ok count stays the node one" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "9 ok, 1 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "5 passed in 0.10s\nFAIL: b\n"'
check "pytest summary does not hide a FAIL: line" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 1 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "ℹ pass 9\nℹ fail 0\n1 passed, 2 failed\n"'
check "node summary does not hide a failing N passed, M failed line" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "9 ok, 2 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "FAIL: x\nFAIL: x\n2 passed, 1 failed\n"; exit 1'
check "the largest failure count of any form is reported" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 2 FAIL, exit 1, head $SHA" ]'

form_out() {
  case "$1" in
    tablefail) printf "name result seconds\na_test.sh  FAIL   1\n" ;;
    tablepass) printf "name result seconds\nb_test.sh  pass   1\n" ;;
    pytestfail) printf "=== 1 failed, 1 passed in 0.10s ===\n" ;;
    pytestpass) printf "=== 3 passed in 0.10s ===\n" ;;
    jestfail) printf "Tests:       1 failed, 1 passed, 2 total\n" ;;
    jestpass) printf "Tests:       3 passed, 3 total\n" ;;
    nodefail) printf "ℹ pass 1\nℹ fail 1\n" ;;
    nodepass) printf "ℹ pass 3\nℹ fail 0\n" ;;
    resfail) printf "Results: 1 passed, 1 failed\n" ;;
    respass) printf "Results: 3 passed, 0 failed\n" ;;
    linefail) printf "FAIL: b\n" ;;
    linepass) printf "PASS: a\n" ;;
  esac
}
export -f form_out
FORMS="table pytest jest node res line"
for f in $FORMS; do
  check "pair table: form $f has a failing and a passing sample" '[ -n "$(form_out ${f}fail)" ] && [ -n "$(form_out ${f}pass)" ]'
  for p in $FORMS; do
    run -- bash -c "form_out ${f}fail; form_out ${p}pass"
    check "pair: failing $f then passing $p reports a failure" '[ "$rc" = 1 ] && ! printf "%s\n" "$out" | head -n 1 | grep -q ", 0 FAIL,"'
    run -- bash -c "form_out ${p}pass; form_out ${f}fail"
    check "pair: passing $p then failing $f reports a failure" '[ "$rc" = 1 ] && ! printf "%s\n" "$out" | head -n 1 | grep -q ", 0 FAIL,"'
  done
done

run -- bash -c 'printf "ok 1 - a\nnot ok 2 - b\n"'
check "a TAP not ok line is a failure" '[ "$rc" = 1 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 1 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "Tests: 1 failed, 2 passed in 0.5s\n"; exit 1'
check "a jest Tests: line with a duration is counted once" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, exit 1, head $SHA" ]'

run -- bash -c 'printf "Tests: 1 passed, 1 total\nTests: 2 passed, 2 total\n"'
check "repeated jest summaries add their ok counts" '[ "$(printf "%s\n" "$out" | head -n 1)" = "3 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "=== 1 passed in 0.1s ===\n=== 4 passed in 0.1s ===\n"'
check "repeated pytest summaries add their ok counts" '[ "$(printf "%s\n" "$out" | head -n 1)" = "5 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "PASS: a\nFAIL: 00\n"'
check "FAIL: 00 is a zero total" '[ "$rc" = 0 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "nothing\n"'
check "no-counts message names the recognised forms, not ok included" 'grep -q "not ok" "$TMP/err" && grep -q "N passed, M failed" "$TMP/err"'

run -- bash -c 'printf "pass: lowercase\nPASSED\n"'
check "unrecognised pass wording is not a count" '[ "$rc" = 2 ] && [ -z "$out" ]'

run -- bash -c 'printf "\033[32mok\033[0m   a\r\nok   b\r\n"'
check "ANSI and CR are stripped" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 0 FAIL, exit 0, head $SHA" ]'

run -- bash -c 'printf "nothing to count\n"'
check "no counts: exit 2" '[ "$rc" = 2 ]'
check "no counts: no block on stdout" '[ -z "$out" ]'
check "no counts: says so on stderr" 'grep -q "no counts" "$TMP/err"'

run -- bash -c 'printf "ok   a\n"; exit 3'
check "non-zero exit with no FAIL lines: exit code kept" '[ "$rc" = 3 ] && [ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 0 FAIL, exit 3, head $SHA" ]'

printf 'ok   x\nok   y\nFAIL z\n' >"$TMP/saved.txt"
run --file "$TMP/saved.txt"
check "--file: summary has no exit field" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, head $SHA" ]'
check "--file: exits 1 when it holds a FAIL" '[ "$rc" = 1 ]'
check "--file: output is in the block" 'printf "%s\n" "$out" | grep -qxF "FAIL z"'

run --sha abcdef1234567 --file "$TMP/saved.txt"
check "--sha overrides the head" '[ "$(printf "%s\n" "$out" | head -n 1)" = "2 ok, 1 FAIL, head abcdef1234567" ]'

echo dirty >"$GIT/untracked"
run -- bash -c 'printf "ok   a\n"'
check "dirty tree is marked" '[ "$(printf "%s\n" "$out" | head -n 1)" = "1 ok, 0 FAIL, exit 0, head $SHA (dirty tree)" ]'
rm -f "$GIT/untracked"

run -- bash -c 'printf "ok   a\n\x60\x60\x60\nnot a fence end\n"'
check "fence is longer than a backtick run in the output" 'printf "%s\n" "$out" | grep -qx "\`\`\`\`"'

run -- bash -c 'i=0; while [ $i -lt 3000 ]; do echo "ok   case number $i with some padding to make the line longer"; i=$((i+1)); done'
check "long output: counts come from the whole output" '[ "$(printf "%s\n" "$out" | head -n 1)" = "3000 ok, 0 FAIL, exit 0, head $SHA" ]'
check "long output: elision is marked" 'printf "%s\n" "$out" | grep -cxF "[pr-proof: 2500 lines elided]" | grep -qx 1'
check "long output: the footer survives" 'printf "%s\n" "$out" | grep -cxF "pr-proof: 3000 ok, 0 FAIL, exit 0, head $SHA" | grep -qx 1'

run -- bash -c 'i=0; while [ $i -lt 300 ]; do printf "ok   %0190d\n" $i; i=$((i+1)); done'
check "few long lines over 40000 bytes: counts from the whole output" '[ "$(printf "%s\n" "$out" | head -n 1)" = "300 ok, 0 FAIL, exit 0, head $SHA" ]'
check "few long lines over 40000 bytes: elision is marked in bytes" 'printf "%s\n" "$out" | grep -cE "^\[pr-proof: [0-9]+ bytes elided\]$" | grep -qx 1'
check "few long lines over 40000 bytes: the block stays under the PR body limit" '[ "${#out}" -lt 45000 ]'

run -- bash -c 'i=0; while [ $i -lt 1000 ]; do printf "ok   %0190d\n" $i; i=$((i+1)); done'
check "many long lines: counts come from the whole output" '[ "$(printf "%s\n" "$out" | head -n 1)" = "1000 ok, 0 FAIL, exit 0, head $SHA" ]'
check "many long lines: the block stays under the PR body limit" '[ "${#out}" -lt 45000 ]'
check "many long lines: the block still closes its fence and details" '[ "$(printf "%s\n" "$out" | tail -n 3 | tr "\n" "|")" = "\`\`\`||</details>|" ]'
check "many long lines: the footer survives" 'printf "%s\n" "$out" | grep -cxF "pr-proof: 1000 ok, 0 FAIL, exit 0, head $SHA" | grep -qx 1'

run -- bash -c 'printf "name  result seconds\na_test.sh  skip   0\n"'
check "a table of only skipped suites has no counts: exit 2" '[ "$rc" = 2 ] && [ -z "$out" ]'

run -- bash -c 'printf "ok   a"'
check "no trailing newline: the footer is its own line" 'printf "%s\n" "$out" | grep -qxF "pr-proof: 1 ok, 0 FAIL, exit 0, head $SHA"'

mkdir -p "$TMP/work"
run -C "$TMP/work" --sha abc -- bash -c 'pwd; printf "ok   a\n"'
check "-C is the command working directory" 'printf "%s\n" "$out" | grep -qxF "$(cd "$TMP/work" && pwd)"'

run -- bash -c 'echo "boom: compile failed"; exit 4'
check "no counts on a command: exit 2" '[ "$rc" = 2 ]'
check "no counts on a command: its exit code and output reach stderr" 'grep -q "exited 4" "$TMP/err" && grep -q "boom: compile failed" "$TMP/err"'

rc=0
"$PP" -C "$TMP" -- bash -c 'printf "ok   a\n"' >/dev/null 2>"$TMP/err" || rc=$?
check "not a git repo without --sha: exit 2" '[ "$rc" = 2 ] && grep -q "head" "$TMP/err"'

rc=0
"$PP" --bogus >/dev/null 2>&1 || rc=$?
check "bad option: exit 2" '[ "$rc" = 2 ]'

rc=0
"$PP" -C "$GIT" >/dev/null 2>&1 || rc=$?
check "no command and no --file: exit 2" '[ "$rc" = 2 ]'

[ "$fail" = 0 ] && echo "all ok" || exit 1
