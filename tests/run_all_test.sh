#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNNER="$REPO/tests/run-all.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0

ok() { echo "ok $1"; }
bad() { echo "FAIL $1" >&2; fail=1; }

mk_suite() {
  printf '#!/bin/bash\n%s\n' "$2" >"$1/$3_test.sh"
}

run_runner() {
  local dir="$1" jobs="$2"
  shift 2
  RUN_RC=0
  RUN_OUT="$(SUITE_DIR="$dir" JOBS="$jobs" "$RUNNER" "$@" 2>&1)" || RUN_RC=$?
}

now() { date +%s; }

SLEEPY="$T/sleepy"
mkdir "$SLEEPY"
for n in a b c d; do mk_suite "$SLEEPY" 'sleep 1; echo slept' "$n"; done

start=$(now)
run_runner "$SLEEPY" 4
secs=$(($(now) - start))
if [ "$RUN_RC" -eq 0 ] && [ "$secs" -le 3 ]; then ok "4 one-second suites finish in ${secs}s with JOBS=4"; else bad "parallel run rc=$RUN_RC took ${secs}s"; fi

order="$(grep -E '^[a-d]_test.sh ' <<<"$RUN_OUT" | awk '{print $1}' | tr '\n' ' ')"
if [ "$order" = "a_test.sh b_test.sh c_test.sh d_test.sh " ]; then ok "summary keeps suite order"; else bad "summary order: $order"; fi

SEQ="$T/seq"
mkdir "$SEQ"
for n in a b c; do mk_suite "$SEQ" "echo start >>$T/seq.log; sleep 0.3; echo end >>$T/seq.log" "$n"; done
run_runner "$SEQ" 1
if [ "$RUN_RC" -eq 0 ] && [ "$(tr '\n' ' ' <"$T/seq.log")" = "start end start end start end " ]; then ok "JOBS=1 runs one suite at a time"; else bad "serial run rc=$RUN_RC"; fi
run_runner "$SLEEPY" 1
if grep -q '^slept$' <<<"$RUN_OUT"; then ok "JOBS=1 streams suite output"; else bad "JOBS=1 output missing"; fi

FAILING="$T/failing"
mkdir "$FAILING"
mk_suite "$FAILING" 'echo fine' good
mk_suite "$FAILING" 'echo distinctive-failure-marker; exit 3' bad

run_runner "$FAILING" 4
if [ "$RUN_RC" -ne 0 ]; then ok "failure exits non-zero"; else bad "failure exited 0"; fi
if grep -qE '^bad_test.sh +FAIL' <<<"$RUN_OUT" && grep -qE '^good_test.sh +pass' <<<"$RUN_OUT"; then ok "summary marks FAIL and pass"; else bad "summary rows wrong"; fi
if grep -q -- '---- log: bad_test.sh' <<<"$RUN_OUT" && grep -q 'distinctive-failure-marker' <<<"$RUN_OUT"; then ok "failing suite log is printed"; else bad "failing log not printed"; fi
if grep -q -- '---- log: good_test.sh' <<<"$RUN_OUT"; then bad "passing suite log printed"; else ok "passing suite log not printed"; fi

run_runner "$FAILING" 1
if [ "$RUN_RC" -ne 0 ]; then ok "JOBS=1 failure exits non-zero"; else bad "JOBS=1 failure exited 0"; fi

run_runner "$FAILING" 4 --only 'good*'
if [ "$RUN_RC" -eq 0 ] && ! grep -q bad_test.sh <<<"$RUN_OUT"; then ok "--only filters suites"; else bad "--only rc=$RUN_RC"; fi

run_runner "$SLEEPY" 4 --only 'a_test.sh,c_test.sh'
if [ "$RUN_RC" -eq 0 ] && grep -qE '^a_test.sh +pass' <<<"$RUN_OUT" && grep -qE '^c_test.sh +pass' <<<"$RUN_OUT" && ! grep -qE '^(b|d)_test.sh' <<<"$RUN_OUT"; then ok "--only takes a comma list and runs the suites matching any of its globs"; else bad "--only comma list rc=$RUN_RC: $RUN_OUT"; fi

run_runner "$SLEEPY" 4 --only 'b*,nothing*'
if [ "$RUN_RC" -eq 0 ] && grep -qE '^b_test.sh +pass' <<<"$RUN_OUT" && ! grep -qE '^(a|c|d)_test.sh' <<<"$RUN_OUT"; then ok "a glob in the list that matches nothing does not stop the others"; else bad "--only partial list rc=$RUN_RC: $RUN_OUT"; fi

run_runner "$SLEEPY" 4 --only '*'
if [ "$RUN_RC" -eq 0 ] && grep -qE '^d_test.sh +pass' <<<"$RUN_OUT"; then ok "--only '*' still matches every suite"; else bad "--only star rc=$RUN_RC: $RUN_OUT"; fi

run_runner "$SLEEPY" 4 --only 'nothing*'
if [ "$RUN_RC" -eq 2 ] && grep -q '^no suite matches --only nothing\*$' <<<"$RUN_OUT"; then ok "--only that matches no suite exits 2 and says so"; else bad "--only no match rc=$RUN_RC: $RUN_OUT"; fi

run_runner "$SLEEPY" 4 --only 'nothing*,other*'
if [ "$RUN_RC" -eq 2 ] && grep -q '^no suite matches --only nothing\*,other\*$' <<<"$RUN_OUT"; then ok "a list where no glob matches exits 2"; else bad "--only no match list rc=$RUN_RC: $RUN_OUT"; fi

list="$(SUITE_DIR="$FAILING" "$RUNNER" --list)"
if [ "$list" = "$(printf 'bad_test.sh\ngood_test.sh')" ]; then ok "--list uses SUITE_DIR"; else bad "--list: $list"; fi

if command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; then
  SLOW="$T/slow"
  mkdir "$SLOW"
  mk_suite "$SLOW" 'sleep 5' slow
  RUN_RC=0
  RUN_OUT="$(SUITE_DIR="$SLOW" JOBS=2 TEST_TIMEOUT=1 "$RUNNER" 2>&1)" || RUN_RC=$?
  if [ "$RUN_RC" -ne 0 ] && grep -q 'timeout after 1s' <<<"$RUN_OUT"; then ok "timeout is reported"; else bad "timeout rc=$RUN_RC"; fi
else
  echo "skip timeout is reported (no timeout or gtimeout on PATH)"
fi

RUN_RC=0
RUN_OUT="$(SUITE_DIR="$FAILING" JOBS=0 "$RUNNER" 2>&1)" || RUN_RC=$?
if [ "$RUN_RC" -eq 2 ]; then ok "JOBS=0 rejected"; else bad "JOBS=0 rc=$RUN_RC"; fi

COVER="$T/cover"
mkdir "$COVER"
mk_suite "$COVER" "echo ran >>$T/cover.log" covered
mk_suite "$COVER" "echo ran-shard >>$T/cover.log" shard
mk_suite "$COVER" "echo ran-plain >>$T/cover.log" plain
cat >"$COVER/isolation-suites.sh" <<'EOS'
#!/bin/bash
case "${1:-}" in
  --shards) echo shard_test.sh ;;
  *) echo tests/covered_test.sh ;;
esac
EOS

: >"$T/cover.log"
run_runner "$COVER" 2
if [ "$RUN_RC" -eq 0 ] && grep -qE '^covered_test.sh +covered' <<<"$RUN_OUT" && grep -qE '^plain_test.sh +pass' <<<"$RUN_OUT" && grep -qE '^shard_test.sh +pass' <<<"$RUN_OUT"; then ok "a suite run by the isolation shards is reported covered"; else bad "covered rows rc=$RUN_RC: $RUN_OUT"; fi
if [ "$(sort "$T/cover.log" | tr '\n' ' ')" = "ran-plain ran-shard " ]; then ok "a covered suite is not run a second time"; else bad "covered suite ran: $(tr '\n' ' ' <"$T/cover.log")"; fi

: >"$T/cover.log"
run_runner "$COVER" 1
if [ "$RUN_RC" -eq 0 ] && grep -q 'covered: runs inside the test_isolation suites' <<<"$RUN_OUT" && [ "$(sort "$T/cover.log" | tr '\n' ' ')" = "ran-plain ran-shard " ]; then ok "JOBS=1 says why a suite did not run"; else bad "JOBS=1 covered rc=$RUN_RC"; fi

: >"$T/cover.log"
run_runner "$COVER" 2 --only 'c*'
if [ "$RUN_RC" -eq 0 ] && grep -qE '^covered_test.sh +pass' <<<"$RUN_OUT" && [ "$(cat "$T/cover.log")" = ran ]; then ok "--only without the isolation shards still runs the suite"; else bad "--only covered rc=$RUN_RC: $RUN_OUT"; fi

ISO="$REPO/tests/isolation-suites.sh"
iso_all="$(bash "$ISO" | sort)"
iso_dealt="$({
  for k in $(seq "$(bash "$ISO" --shard-count)"); do bash "$ISO" --shard "$k"; done
  bash "$ISO" --timed
} | sort)"
if [ -n "$iso_all" ] && [ "$iso_all" = "$iso_dealt" ] && [ -z "$(sort <<<"$iso_dealt" | uniq -d)" ]; then ok "the isolation shards run every covered suite exactly once"; else bad "isolation shards do not partition the covered suites"; fi
if [ "$(bash "$ISO" --shards | wc -l | tr -d ' ')" = "$(bash "$ISO" --shard-count)" ] && [ -f "$REPO/tests/$(bash "$ISO" --shards | tail -n 1)" ]; then ok "every isolation shard has a suite file"; else bad "isolation shard files missing"; fi

mkdir -p "$T/npmhome/.npm" "$T/npmsuite"
cat >"$T/npmsuite/seen_test.sh" <<'SUITE'
#!/bin/bash
printf '%s|%s\n' "$HOME" "${npm_config_cache:-unset}" >"$OUT_FILE"
SUITE
cat >"$T/npmsuite/skipper_test.sh" <<'SUITE'
#!/bin/bash
echo "ok   inner check"
echo "skip real tsc (not installable)"
SUITE
iso_probe() {
  env -u npm_config_cache ${1:+npm_config_cache="$1"} HOME="$T/npmhome" OUT_FILE="$T/npm.seen" \
    bash -c ". \"\$1\"; ISO_TMP=\"\$2\"; mkdir -p \"\$ISO_TMP\"; iso_run_one \"\$3\"" _ "$REPO/tests/isolation_lib.sh" "$T/isotmp" "$T/npmsuite/seen_test.sh"
  cat "$T/npm.seen"
}
if [ "$(iso_probe)" = "$T/isotmp/seen-home|$T/npmhome/.npm" ]; then ok "an isolated suite gets the caller's npm cache under its empty HOME"; else bad "isolated suite npm cache: $(iso_probe)"; fi
if [ "$(iso_probe /custom/cache)" = "$T/isotmp/seen-home|/custom/cache" ]; then ok "an isolated suite keeps a configured npm cache"; else bad "isolated suite configured npm cache: $(iso_probe /custom/cache)"; fi
probe_out="$(HOME="$T/npmhome" ISOLATION_LOG_DIR="$T/isologs" bash -c '. "$1"; ISO_TMP="$2"; mkdir -p "$ISO_TMP"; iso_run_one "$3"; iso_report "$3"' _ "$REPO/tests/isolation_lib.sh" "$T/isotmp2" "$T/npmsuite/skipper_test.sh")"
if grep -q '^note skipper: skip real tsc (not installable)$' <<<"$probe_out" && grep -q '^ok   skipper passes under a fresh HOME$' <<<"$probe_out"; then ok "a skip line inside an isolated suite is printed as a note"; else bad "isolated skip note: $probe_out"; fi
if grep -q '^ok   inner check$' "$T/isologs/skipper.out"; then ok "ISOLATION_LOG_DIR keeps the isolated suite output"; else bad "ISOLATION_LOG_DIR missing the suite output"; fi

cat >"$T/npmsuite/failer_test.sh" <<'SUITE'
#!/bin/bash
echo "ok   inner fine"
echo "FAIL inner broke"
echo "ok   inner fine again"
exit 1
SUITE
fail_out="$(HOME="$T/npmhome" bash -c '. "$1"; ISO_TMP="$2"; mkdir -p "$ISO_TMP"; iso_run_one "$3"; iso_report "$3"' _ "$REPO/tests/isolation_lib.sh" "$T/isotmp3" "$T/npmsuite/failer_test.sh")"
if grep -q '^failed failer: FAIL inner broke$' <<<"$fail_out" && grep -q '^FAIL failer passes under a fresh HOME$' <<<"$fail_out"; then ok "a failing isolated suite has every FAIL line printed, not only its last five lines"; else bad "isolated failure lines: $fail_out"; fi

exit "$fail"
