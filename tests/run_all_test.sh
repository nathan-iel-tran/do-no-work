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
iso_files="$(cd "$REPO/tests" && find . -maxdepth 1 -name 'test_isolation*_test.sh' | sed 's#^\./##' | sort)"
if [ -n "$iso_files" ] && [ "$(bash "$ISO" --shards | sort)" = "$iso_files" ]; then ok "--shards lists exactly the test_isolation shard files on disk"; else bad "--shards differs from the files on disk: $(bash "$ISO" --shards | tr '\n' ' ')"; fi
iso_unrecorded=""
for shard_file in $(bash "$ISO" --shards); do
  for seconds_file in suite-seconds.txt suite-seconds.Linux.txt; do
    if ! grep -qE "^$shard_file [0-9]+$" "$REPO/tests/$seconds_file"; then iso_unrecorded="$iso_unrecorded $seconds_file:$shard_file"; fi
  done
done
if [ -z "$iso_unrecorded" ]; then ok "every isolation shard has a recorded seconds line in both seconds files"; else bad "isolation shards with no seconds line:$iso_unrecorded"; fi
iso_timed_shard="$(bash "$ISO" --timed-shard)"
iso_untimed_dealt="$(for k in $(seq "$(bash "$ISO" --shard-count)"); do if [ "$k" != "$iso_timed_shard" ]; then bash "$ISO" --shard "$k"; fi; done | sort)"
if [ -z "$(bash "$ISO" --shard "$iso_timed_shard")" ] && [ -n "$(bash "$ISO" --timed)" ] && [ "$iso_untimed_dealt" = "$(bash "$ISO" --untimed | sort)" ]; then ok "the timed shard deals no untimed suite and the other shards deal no timed suite"; else bad "timed shard mixes timed and untimed suites"; fi

DEAL="$T/deal"
mkdir -p "$DEAL/tests"
cp "$REPO/tests/isolation-suites.sh" "$DEAL/tests/isolation-suites.sh"
covered_mark="/claude/""hooks"
timed_mark="want ""under"
for n in a b c d e f g h; do echo "# $covered_mark" >"$DEAL/tests/${n}_test.sh"; done
echo "# $covered_mark $timed_mark 1ms" >"$DEAL/tests/z_test.sh"
deal_out="$(for k in 1 2 3 4 5 6; do echo "$k: $(WEIGHTS='a:100 b:60 c:50 d:40 e:30 f:20 g:10 h:5' bash "$DEAL/tests/isolation-suites.sh" --shard "$k" | sed 's#^tests/##; s#_test.sh##' | tr '\n' ' ')"; done)"
if [ "$deal_out" = "$(printf '1: a \n2: b \n3: c h \n4: d g \n5: e f \n6: ')" ]; then ok "suites are dealt heaviest first, each to the least-loaded untimed shard"; else bad "deal: $deal_out"; fi

ISOSER="$T/isoser"
mkdir -p "$ISOSER/tests"
cp "$REPO/tests/isolation_lib.sh" "$ISOSER/tests/isolation_lib.sh"
cat >"$ISOSER/tests/isolation-suites.sh" <<'EOS'
#!/bin/bash
case "$1" in
  --timed-shard) echo 3 ;;
  --timed) echo tests/t1_test.sh; echo tests/t2_test.sh; echo tests/t3_test.sh ;;
  --shard) : ;;
esac
EOS
for n in t1 t2 t3; do
  cat >"$ISOSER/tests/${n}_test.sh" <<'EOS'
#!/bin/bash
echo "s $$" >>"$SLOT_LOG"
sleep 1
echo "e $$" >>"$SLOT_LOG"
EOS
done
: >"$T/iso-serial.log"
ISO_RC=0
SLOT_LOG="$T/iso-serial.log" ISOLATION_JOBS=4 bash -c '. "$1"; iso_main 3' _ "$ISOSER/tests/isolation_lib.sh" >/dev/null 2>&1 || ISO_RC=$?
iso_peak="$(awk '$1 == "s" { cur++; if (cur > max) max = cur } $1 == "e" { cur-- } END { print max + 0 }' "$T/iso-serial.log")"
iso_started="$(grep -c '^s ' "$T/iso-serial.log")"
if [ "$ISO_RC" -eq 0 ] && [ "$iso_started" -eq 3 ] && [ "$iso_peak" -eq 1 ]; then ok "the timed shard runs its suites one at a time (peak $iso_peak of $iso_started)"; else bad "timed shard rc=$ISO_RC started=$iso_started peak=$iso_peak"; fi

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
if grep -Eq '^time skipper [0-9]+s$' <<<"$probe_out"; then ok "an isolated suite reports the seconds it took"; else bad "isolated suite seconds line missing: $probe_out"; fi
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

SLOT_SUITES="$T/slotsuites"
mkdir "$SLOT_SUITES"
for n in a b c d e f; do
  mk_suite "$SLOT_SUITES" "echo \"s \$\$\" >>\"\$SLOT_LOG\"; sleep 1; echo \"e \$\$\" >>\"\$SLOT_LOG\"" "$n"
done

slot_run() {
  env -u GITHUB_ACTIONS SLOT_LOG="$T/slot.log" DNW_SLOTS_DIR="$T/slots" DNW_HOST_SLOTS="$1" \
    SUITE_DIR="$SLOT_SUITES" JOBS=6 "$RUNNER" >/dev/null 2>&1
}

: >"$T/slot.log"
slot_run 3 &
pid_a=$!
slot_run 3 &
pid_b=$!
rc_a=0
rc_b=0
wait "$pid_a" || rc_a=$?
wait "$pid_b" || rc_b=$?
peak="$(awk '$1 == "s" { cur++; if (cur > max) max = cur } $1 == "e" { cur-- } END { print max + 0 }' "$T/slot.log")"
started="$(grep -c '^s ' "$T/slot.log")"
if [ "$rc_a$rc_b" = 00 ] && [ "$started" -eq 12 ] && [ "$peak" -eq 3 ]; then ok "two concurrent runs share DNW_HOST_SLOTS=3 (peak $peak of 12 suites)"; else bad "slots rc=$rc_a/$rc_b started=$started peak=$peak"; fi
if [ -z "$(ls "$T/slots")" ]; then ok "a finished run releases every slot"; else bad "slots left behind: $(ls "$T/slots")"; fi

mkdir -p "$T/stale"
sleep 0 &
dead=$!
wait "$dead"
ln -s "$dead" "$T/stale/slot.1"
: >"$T/slot.log"
RUN_RC=0
env -u GITHUB_ACTIONS SLOT_LOG="$T/slot.log" DNW_SLOTS_DIR="$T/stale" DNW_HOST_SLOTS=1 SUITE_DIR="$SLOT_SUITES" JOBS=2 "$RUNNER" --only 'a*' >/dev/null 2>&1 || RUN_RC=$?
if [ "$RUN_RC" -eq 0 ] && [ "$(grep -c '^e ' "$T/slot.log")" -eq 1 ] && [ -z "$(ls "$T/stale")" ]; then ok "a slot held by a dead pid is reclaimed"; else bad "stale slot rc=$RUN_RC: $(ls "$T/stale")"; fi

race_slot="$(
  dir="$T/race-slot"
  mkdir -p "$dir"
  . "$RUNNER"
  SLOTS_DIR="$dir"
  holder="$$"
  raced=0
  readlink() {
    if [ "$raced" -eq 0 ] && [ "${1:-}" = "$dir/slot.1" ]; then
      raced=1
      command ln -s "$holder" "$dir/slot.1"
      return 1
    fi
    command readlink "$@"
  }
  slot_reclaim 1 ""
  command readlink "$dir/slot.1" || true
)"
if [ -n "$race_slot" ]; then ok "a slot claimed while a reclaim looks at it is not removed"; else bad "reclaim removed a freshly claimed slot"; fi

race_try="$(
  dir="$T/race-try"
  mkdir -p "$dir"
  . "$RUNNER"
  SLOTS_DIR="$dir"
  ln -s "$$" "$dir/slot.1"
  readlink() { return 1; }
  slot_reclaim() { echo reclaimed; }
  slot_try 1 || true
)"
if [ -z "$race_try" ]; then ok "a slot whose owner reads as empty is retried, not reclaimed"; else bad "slot_try reclaimed a slot with an empty owner"; fi

race_guard="$(
  dir="$T/race-guard"
  mkdir -p "$dir"
  . "$RUNNER"
  SLOTS_DIR="$dir"
  holder="$$"
  raced=0
  ln -s "$holder" "$dir/reclaim"
  readlink() {
    if [ "$raced" -eq 0 ] && [ "${1:-}" = "$dir/reclaim" ]; then
      raced=1
      command rm -f "$dir/reclaim"
      command ln -s "$holder" "$dir/reclaim"
      return 1
    fi
    command readlink "$@"
  }
  slot_reclaim 1 "99999999"
  command readlink "$dir/reclaim" || true
)"
if [ -n "$race_guard" ]; then ok "a reclaim guard taken by another run is not removed"; else bad "reclaim removed another run's guard"; fi

RUN_RC=0
GITHUB_ACTIONS=true SLOT_LOG="$T/slot.log" DNW_SLOTS_DIR="$T/ci-slots" DNW_HOST_SLOTS=1 SUITE_DIR="$SLOT_SUITES" JOBS=2 "$RUNNER" --only 'a*' >/dev/null 2>&1 || RUN_RC=$?
if [ "$RUN_RC" -eq 0 ] && [ ! -e "$T/ci-slots" ]; then ok "host slots are a no-op under GITHUB_ACTIONS"; else bad "CI slots rc=$RUN_RC"; fi

RUN_RC=0
env -u GITHUB_ACTIONS SLOT_LOG="$T/slot.log" DNW_SLOTS_DIR="$T/off-slots" DNW_HOST_SLOTS=0 SUITE_DIR="$SLOT_SUITES" JOBS=2 "$RUNNER" --only 'a*' >/dev/null 2>&1 || RUN_RC=$?
if [ "$RUN_RC" -eq 0 ] && [ ! -e "$T/off-slots" ]; then ok "DNW_HOST_SLOTS=0 turns host slots off"; else bad "slots off rc=$RUN_RC"; fi

RUN_RC=0
env -u GITHUB_ACTIONS DNW_SLOTS_HELD=1 SLOT_LOG="$T/slot.log" DNW_SLOTS_DIR="$T/held-slots" DNW_HOST_SLOTS=1 SUITE_DIR="$SLOT_SUITES" JOBS=2 "$RUNNER" --only 'a*' >/dev/null 2>&1 || RUN_RC=$?
if [ "$RUN_RC" -eq 0 ] && [ ! -e "$T/held-slots" ]; then ok "a run inside another run-all.sh takes no slots of its own"; else bad "held slots rc=$RUN_RC"; fi

RUN_RC=0
env -u GITHUB_ACTIONS DNW_HOST_SLOTS=x SUITE_DIR="$SLOT_SUITES" "$RUNNER" >/dev/null 2>&1 || RUN_RC=$?
if [ "$RUN_RC" -eq 2 ]; then ok "a bad DNW_HOST_SLOTS is rejected"; else bad "bad slots rc=$RUN_RC"; fi

MK="$T/mk"
mkdir -p "$MK" "$T/mk-tmp"
# shellcheck disable=SC2016 # expanded by the generated suite, not here
mk_suite "$MK" 'type -t mktemp >"$MK_OUT/which"; mktemp -d >"$MK_OUT/bare"; mktemp "$MK_OUT/tpl.XXXXXX" >"$MK_OUT/tpl"; mktemp -u >"$MK_OUT/dry"; mktemp -q -d >"$MK_OUT/quiet"; PATH="$MK_OUT/fakebin:$PATH" mktemp -d >"$MK_OUT/override"' mk

run_mk() {
  RUN_RC=0
  rm -f "$T/which" "$T/bare" "$T/tpl" "$T/dry" "$T/quiet" "$T/override"
  env "$@" MK_OUT="$T" SUITE_DIR="$MK" JOBS=1 "$RUNNER" >/dev/null 2>&1 || RUN_RC=$?
}
seen() { cat "$T/$1" 2>/dev/null || true; }

mkdir -p "$T/fakebin"
printf '#!/bin/bash\necho fake-mktemp\n' >"$T/fakebin/mktemp"
chmod +x "$T/fakebin/mktemp"

run_mk DNW_FORCE_MKTEMP_SHIM=1 TMPDIR="$T/mk-tmp/"
case "$(seen override)" in fake-mktemp) ok "a mktemp a suite puts first on PATH still wins" ;; *) bad "PATH override gave: $(seen override)" ;; esac
case "$(seen which)" in function) ok "the forced run resolves mktemp to the runner's exported function" ;; *) bad "forced run mktemp is: $(seen which) (rc=$RUN_RC)" ;; esac
case "$(seen bare)" in "$T/mk-tmp/"*"/tmp."*) ok "a suite's bare mktemp -d lands under TMPDIR" ;; *) bad "bare mktemp -d gave: $(seen bare)" ;; esac
case "$(seen tpl)" in "$T/tpl."*) ok "mktemp with a template is left alone" ;; *) bad "templated mktemp changed: $(seen tpl)" ;; esac
dry="$(seen dry)"
case "$dry" in "$T/mk-tmp/"*"/tmp."*) if [ ! -e "$dry" ]; then ok "mktemp -u names a path under TMPDIR without creating it"; else bad "mktemp -u created $dry"; fi ;; *) bad "mktemp -u gave: $dry" ;; esac
case "$(seen quiet)" in "$T/mk-tmp/"*"/tmp."*) ok "mktemp -q -d lands under TMPDIR" ;; *) bad "mktemp -q -d gave: $(seen quiet)" ;; esac

run_mk -u TMPDIR DNW_FORCE_MKTEMP_SHIM=1
case "$(seen bare)" in /tmp/t.*/tmp.*) ok "with TMPDIR unset the shim falls back to /tmp" ;; *) bad "unset TMPDIR gave: $(seen bare) (rc=$RUN_RC)" ;; esac
rm -rf "$(seen bare)" "$(seen quiet)"

if [ "$(uname -s)" != Darwin ]; then
  run_mk TMPDIR="$T/mk-tmp"
  case "$(seen which)" in function) bad "the function was exported on $(uname -s) without being forced" ;; *) ok "the function is not exported off Darwin unless forced" ;; esac
else
  run_mk TMPDIR="$T/mk-tmp"
  case "$(seen which)" in function) ok "Darwin exports the runner's mktemp function without being forced" ;; *) bad "unforced Darwin run mktemp is: $(seen which) (rc=$RUN_RC)" ;; esac
  case "$(seen bare)" in "$T/mk-tmp/"*"/tmp."*) ok "unforced Darwin bare mktemp -d lands under TMPDIR" ;; *) bad "unforced Darwin bare mktemp -d gave: $(seen bare)" ;; esac
fi

SHIMS="$T/shims"
mkdir "$SHIMS"
# shellcheck disable=SC2016 # expanded by the generated suite, not here
for n in a b; do mk_suite "$SHIMS" 'test -x "$STUB_SHIM_BIN" && echo "$STUB_SHIM_BIN" >"$SHIM_OUT/${0##*/}.shim"' "$n"; done
RUN_RC=0
env -u STUB_SHIM_BIN SHIM_OUT="$T" SUITE_DIR="$SHIMS" JOBS=2 "$RUNNER" >/dev/null 2>&1 || RUN_RC=$?
shim_a="$(cat "$T/a_test.sh.shim" 2>/dev/null || true)"
shim_b="$(cat "$T/b_test.sh.shim" 2>/dev/null || true)"
if [ "$RUN_RC" -eq 0 ] && [ -n "$shim_a" ] && [ "$shim_a" = "$shim_b" ]; then ok "every suite gets the one stub shim the runner built"; else bad "stub shim rc=$RUN_RC a=$shim_a b=$shim_b"; fi
if [ -n "$shim_a" ] && [ ! -e "$shim_a" ]; then ok "the runner removes the stub shim on exit"; else bad "stub shim left behind: $shim_a"; fi

exit "$fail"
