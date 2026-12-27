#!/bin/bash
set -uo pipefail
export DNW_HOST_SLOTS=0
unset DNW_SLOTS_HELD SUITE_SECONDS
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNNER="$REPO/tests/run-all.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

mk_suite() { printf '#!/bin/bash\n%s\n' "$2" > "$1/$3_test.sh"; }

weights() {
  : > "$T/seconds"
  local pair
  for pair in "$@"; do printf '%s %s\n' "${pair%%=*}" "${pair#*=}" >> "$T/seconds"; done
}

part() { SUITE_DIR="$1" SUITE_SECONDS="$T/seconds" "$RUNNER" --list --part "$2"; }
lines() { tr '\n' ' ' | sed 's/ $//'; }

echo "-- the real suite list"
ALL="$("$RUNNER" --list | LC_ALL=C sort)"
check "there are suites to split" '[ "$(grep -c . <<< "$ALL")" -gt 50 ]'
for n in 1 2 3 4 5; do
  joined=""
  i=1
  while [ "$i" -le "$n" ]; do
    joined="$joined$("$RUNNER" --list --part "$i/$n")"$'\n'
    i=$((i + 1))
  done
  union="$(printf '%s' "$joined" | grep . | LC_ALL=C sort)"
  check "$n part(s): the parts together are exactly --list" '[ "$union" = "$ALL" ]'
  check "$n part(s): no suite is in two parts" '[ -z "$(printf "%s\n" "$union" | uniq -d)" ]'
done
check "the split is the same on a second call" '[ "$("$RUNNER" --list --part 1/2)" = "$("$RUNNER" --list --part 1/2)" ]'
check "part 1 of 1 is the whole list" '[ "$("$RUNNER" --list --part 1/1 | LC_ALL=C sort)" = "$ALL" ]'
check "--check-parts 2 passes on the real suites" '"$RUNNER" --check-parts 2 > "$T/chk" 2>&1'
check "--check-parts prints one line per part" '[ "$(grep -c "^part [12]/2: " "$T/chk")" = 2 ]'

echo "-- recorded seconds balance the two halves"
REAL_SECONDS="$REPO/tests/suite-seconds.$(uname -s).txt"
[ -f "$REAL_SECONDS" ] || REAL_SECONDS="$REPO/tests/suite-seconds.txt"
sum_part() {
  "$RUNNER" --list --part "$1/2" | awk -v wf="$REAL_SECONDS" '
    BEGIN { while ((getline l < wf) > 0) { split(l, f, " "); if (f[1] !~ /^#/ && f[2] ~ /^[0-9]+$/) w[f[1]] = f[2] } }
    { s += ($0 in w) ? w[$0] : 5 } END { print s + 0 }'
}
S1="$(sum_part 1)"
S2="$(sum_part 2)"
check "both halves carry recorded time ($S1 s and $S2 s)" '[ "$S1" -gt 100 ] && [ "$S2" -gt 100 ]'
check "the larger half is at most 1.2 times the smaller" '[ $((S1 * 10)) -le $((S2 * 12)) ] && [ $((S2 * 10)) -le $((S1 * 12)) ]'
check "tests/suite-seconds.txt exists and its lines are '<suite> <seconds>'" '[ -f "$REPO/tests/suite-seconds.txt" ] && ! grep -vE "^(#.*|[A-Za-z0-9_.-]+ [0-9]+)$" "$REPO/tests/suite-seconds.txt" | grep -q .'

echo "-- the split on a small suite directory"
D="$T/d"
mkdir "$D"
for n in a b c d; do mk_suite "$D" "echo ran-$n" "$n"; done
weights a_test.sh=100 b_test.sh=60 c_test.sh=50 d_test.sh=40
check "longest first, each to the lightest part: part 1 is a and d" '[ "$(part "$D" 1/2 | LC_ALL=C sort | lines)" = "a_test.sh d_test.sh" ]'
check "part 2 is b and c" '[ "$(part "$D" 2/2 | LC_ALL=C sort | lines)" = "b_test.sh c_test.sh" ]'
weights a_test.sh=3
check "suites with no recorded seconds count 5, so listed a (3 s) is dealt after them: part 1 is b and d" '[ "$(part "$D" 1/2 | LC_ALL=C sort | lines)" = "b_test.sh d_test.sh" ]'
check "part 2 is c and a" '[ "$(part "$D" 2/2 | LC_ALL=C sort | lines)" = "a_test.sh c_test.sh" ]'
weights
check "equal seconds split by name: part 1 is a and c" '[ "$(part "$D" 1/2 | LC_ALL=C sort | lines)" = "a_test.sh c_test.sh" ]'
check "equal seconds split by name: part 2 is b and d" '[ "$(part "$D" 2/2 | LC_ALL=C sort | lines)" = "b_test.sh d_test.sh" ]'
rm -f "$T/seconds"
check "no seconds file at all: every suite is still in a part" '[ "$( { part "$D" 1/2; part "$D" 2/2; } | LC_ALL=C sort | lines)" = "a_test.sh b_test.sh c_test.sh d_test.sh" ]'
printf '# a comment\nb_test.sh notanumber\na_test.sh 7\n\n' > "$T/seconds"
check "comments, blanks and bad numbers are ignored: a is 7 s, b has no usable number so counts 5, part 1 is a and d" '[ "$(part "$D" 1/2 | LC_ALL=C sort | lines)" = "a_test.sh d_test.sh" ]'
check "comments, blanks and bad numbers are ignored: part 2 is b and c" '[ "$(part "$D" 2/2 | LC_ALL=C sort | lines)" = "b_test.sh c_test.sh" ]'
weights a_test.sh=100 b_test.sh=60 c_test.sh=50 d_test.sh=40

echo "-- running a part"
run() {
  RUN_RC=0
  RUN_OUT="$(SUITE_DIR="$D" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" "$@" 2>&1)" || RUN_RC=$?
}
run --part 1/2
check "part 1 runs a and d and nothing else" '[ "$RUN_RC" -eq 0 ] && grep -q "^ran-a$" <<< "$RUN_OUT" && grep -q "^ran-d$" <<< "$RUN_OUT" && ! grep -q "ran-[bc]" <<< "$RUN_OUT"'
check "the summary lists only its suites" 'grep -qE "^a_test.sh +pass" <<< "$RUN_OUT" && ! grep -qE "^b_test.sh" <<< "$RUN_OUT"'
check "it says which part it ran" 'grep -q "part 1/2: 2 suites" <<< "$RUN_OUT"'
run --part 2/2
check "part 2 runs b and c" '[ "$RUN_RC" -eq 0 ] && grep -q "^ran-b$" <<< "$RUN_OUT" && grep -q "^ran-c$" <<< "$RUN_OUT" && ! grep -q "ran-[ad]" <<< "$RUN_OUT"'
run --part 1/2 --only 'd*'
check "--only narrows a part: only d runs" '[ "$RUN_RC" -eq 0 ] && grep -q "^ran-d$" <<< "$RUN_OUT" && ! grep -q "ran-a" <<< "$RUN_OUT"'
run --only 'b*' --part 1/2
check "--only and --part must both match: b is in part 2, so nothing runs" '[ "$RUN_RC" -eq 0 ] && ! grep -q "ran-b" <<< "$RUN_OUT"'
check "a part that holds none of the --only suites says so" 'grep -q "^part 1/2 holds no suite that matches --only b\*$" <<< "$RUN_OUT"'
run --only 'zz*' --part 1/2
check "--only that matches no suite in any part still exits 2" '[ "$RUN_RC" -eq 2 ]'
mk_suite "$D" 'exit 3' d
run --part 1/2
check "a failing suite in a part fails the part" '[ "$RUN_RC" -ne 0 ] && grep -qE "^d_test.sh +FAIL" <<< "$RUN_OUT"'
mk_suite "$D" 'echo ran-d' d

echo "-- bad values"
for v in 3/2 0/2 1 a/b 1/0 /2 1/ 1/2/3 -1/2; do
  rc=0; "$RUNNER" --list --part "$v" > /dev/null 2>&1 || rc=$?
  check "--part $v exits 2" '[ "$rc" -eq 2 ]'
done
rc=0; "$RUNNER" --part > /dev/null 2>&1 || rc=$?
check "--part with no value exits 2" '[ "$rc" -eq 2 ]'
for v in 0 x -1 ""; do
  rc=0; "$RUNNER" --check-parts "$v" > /dev/null 2>&1 || rc=$?
  check "--check-parts '$v' exits 2" '[ "$rc" -eq 2 ]'
done

echo "-- the skill suites go through the split too"
SKILL_ALL=""
for i in 1 2; do
  expect="$("$RUNNER" --list --part "$i/2" | grep '^tighten-' | lines)"
  got="$("$RUNNER" --part "$i/2" --only 'tighten-*' 2>&1 | grep -E '^tighten-[a-z]+ ' | awk '{ print $1 }' | lines)"
  check "part $i/2 runs the skill suites it lists and no others ($expect)" '[ "$got" = "$expect" ]'
  SKILL_ALL="$SKILL_ALL $got"
done
check "the two parts together run each skill suite once" '[ "$(tr " " "\n" <<< "$SKILL_ALL" | grep . | LC_ALL=C sort | lines)" = "tighten-preflight tighten-tier" ]'

echo "-- a suite the isolation shards cover, with the shards in the other part"
COV="$T/cover"
mkdir "$COV"
mk_suite "$COV" "echo ran >>$T/cover.log" covered
mk_suite "$COV" "echo ran-shard >>$T/cover.log" shard
mk_suite "$COV" "echo ran-plain >>$T/cover.log" plain
printf '#!/bin/bash\ncase "${1:-}" in\n  --shards) echo shard_test.sh ;;\n  *) echo tests/covered_test.sh ;;\nesac\n' > "$COV/isolation-suites.sh"
weights covered_test.sh=1 plain_test.sh=1 shard_test.sh=10
check "the shard is alone in part 1 and the covered suite is in part 2" '[ "$(part "$COV" 1/2 | lines)" = "shard_test.sh" ] && part "$COV" 2/2 | grep -q covered_test.sh'
: > "$T/cover.log"
COV1="$(SUITE_DIR="$COV" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" --part 1/2 2>&1)"
COV2="$(SUITE_DIR="$COV" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" --part 2/2 2>&1)"
check "the covered suite is reported covered in the part that holds it" 'grep -q "covered: runs inside the test_isolation suites" <<< "$COV2"'
check "every suite ran once across the two parts and the covered one was left to its shards" '[ "$(sort "$T/cover.log" | lines)" = "ran-plain ran-shard" ]'

echo "-- --check-parts catches a split that drops, repeats or invents a suite"
inject() {
  ( set +e; export SUITE_DIR="$D" SUITE_SECONDS="$T/seconds"; source "$RUNNER"; eval "$1"; check_parts 2 ) > "$T/inj" 2>&1
  INJ_RC=$?
}
inject ':'
check "the real function passes on the small directory" '[ "$INJ_RC" -eq 0 ]'
inject 'part_names() { assign_parts "$2" | awk -F "\t" -v i="$1" "\$1 == i { print \$2 }" | grep -v "^a_test.sh$"; }'
check "a suite in no part: exit 1 and the suite is named" '[ "$INJ_RC" -eq 1 ] && grep -q "missing from every part: a_test.sh" "$T/inj"'
inject 'part_names() { assign_parts "$2" | awk -F "\t" -v i="$1" "\$1 == i { print \$2 }"; [ "$1" = 2 ] && echo a_test.sh; return 0; }'
check "a suite in two parts: exit 1 and the suite is named" '[ "$INJ_RC" -eq 1 ] && grep -q "in more than one part: a_test.sh" "$T/inj"'
check "a suite in two parts is not also reported as not a suite" '! grep -q "not a suite" "$T/inj"'
inject 'part_names() { assign_parts "$2" | awk -F "\t" -v i="$1" "\$1 == i { print \$2 }"; [ "$1" = 1 ] && echo ghost_test.sh; return 0; }'
check "a name that is not a suite: exit 1 and the name is given" '[ "$INJ_RC" -eq 1 ] && grep -q "not a suite: ghost_test.sh" "$T/inj"'
inject 'part_names() { [ "$1" = 1 ] && list_names; return 0; }'
check "an empty part: exit 1" '[ "$INJ_RC" -eq 1 ] && grep -q "part 2/2 is empty" "$T/inj"'
E="$T/e"
mkdir "$E"
mk_suite "$E" 'echo one' only
rc=0; SUITE_DIR="$E" SUITE_SECONDS="$T/seconds" "$RUNNER" --check-parts 2 > "$T/chk2" 2>&1 || rc=$?
check "fewer suites than parts leaves a part empty: exit 1" '[ "$rc" -eq 1 ] && grep -q "part 2/2 is empty" "$T/chk2"'

echo "-- suites launch in order of recorded seconds, highest first, ties by name"
L="$T/launch"
mkdir "$L"
for n in a b c d e; do mk_suite "$L" "echo $n >>$T/order.log" "$n"; done
weights c_test.sh=50 e_test.sh=50 a_test.sh=10 b_test.sh=10 d_test.sh=70
: > "$T/order.log"
SUITE_DIR="$L" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" > /dev/null 2>&1
check "highest seconds first, ties by name" '[ "$(lines < "$T/order.log")" = "d c e a b" ]'
weights a_test.sh=1
: > "$T/order.log"
SUITE_DIR="$L" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" > /dev/null 2>&1
check "a suite with no entry counts 5, so a (1 s) launches last" '[ "$(lines < "$T/order.log")" = "b c d e a" ]'
: > "$T/order.log"
SUITE_DIR="$L" SUITE_SECONDS="$T/none" JOBS=1 "$RUNNER" > /dev/null 2>&1
check "no seconds file: alphabetical" '[ "$(lines < "$T/order.log")" = "a b c d e" ]'
weights c_test.sh=50 e_test.sh=50 a_test.sh=10 b_test.sh=10 d_test.sh=70
: > "$T/order.log"
SUITE_DIR="$L" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" --only 'a*,c*,d*' > /dev/null 2>&1
check "--only keeps the seconds order" '[ "$(lines < "$T/order.log")" = "d c a" ]'
: > "$T/order.log"
SUITE_DIR="$L" SUITE_SECONDS="$T/seconds" JOBS=1 "$RUNNER" --part 1/2 > /dev/null 2>&1
check "a part keeps the seconds order" '[ "$(lines < "$T/order.log")" = "d a b" ]'
check "run-all.sh no longer keeps a hand-made launch list" '! grep -q SLOWEST_FIRST "$RUNNER"'

echo "-- the default seconds file follows the OS"
OS="$(uname -s)"
F="$T/fake"
mkdir -p "$F/tests"
cp "$RUNNER" "$F/tests/run-all.sh"
for n in a b c; do mk_suite "$F/tests" "echo $n >>$T/order.log" "$n"; done
fake_order() {
  : > "$T/order.log"
  SUITE_DIR="$F/tests" JOBS=1 "$@" bash "$F/tests/run-all.sh" > /dev/null 2>&1
  lines < "$T/order.log"
}
printf 'a_test.sh 9\nb_test.sh 8\nc_test.sh 7\n' > "$F/tests/suite-seconds.txt"
check "no OS file: tests/suite-seconds.txt is used" '[ "$(fake_order env)" = "a b c" ]'
printf 'a_test.sh 1\nb_test.sh 2\nc_test.sh 3\n' > "$F/tests/suite-seconds.$OS.txt"
check "tests/suite-seconds.$OS.txt wins when present" '[ "$(fake_order env)" = "c b a" ]'
printf 'a_test.sh 5\nb_test.sh 9\nc_test.sh 1\n' > "$T/explicit"
check "an explicit SUITE_SECONDS beats the OS file" '[ "$(fake_order env SUITE_SECONDS="$T/explicit")" = "b a c" ]'
check "the OS file for this machine exists in the repo" '[ -f "$REPO/tests/suite-seconds.$OS.txt" ] || [ "$OS" != Linux ]'
check "the Linux file lines are '<suite> <seconds>'" '! grep -vE "^(#.*|[A-Za-z0-9_.-]+ [0-9]+)$" "$REPO/tests/suite-seconds.Linux.txt" | grep -q .'
check "--check-parts 3 passes on the real suites" '"$RUNNER" --check-parts 3 > "$T/chk3" 2>&1'
check "--check-parts 4 passes on the real suites" '"$RUNNER" --check-parts 4 > "$T/chk4" 2>&1'
check "--check-parts 2 passes on the real suites again" '"$RUNNER" --check-parts 2 > "$T/chk2b" 2>&1'

if [ "$fail" -ne 0 ]; then
  exit 1
fi
