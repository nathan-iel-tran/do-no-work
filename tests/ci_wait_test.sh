#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin" "$TMP/seq" "$TMP/hintbin"
cat > "$TMP/bin/gh" <<'FAKE'
#!/bin/bash
n=$(( $(cat "$FAKE_SEQ/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_SEQ/count"
f="$FAKE_SEQ/$n.json"
[ -f "$f" ] || f=$(ls "$FAKE_SEQ"/*.json | sort -V | tail -1)
cat "$f"
FAKE
chmod +x "$TMP/bin/gh"
unset CI_WAIT_BACKGROUND
export PATH="$TMP/bin:$PATH" FAKE_SEQ="$TMP/seq" CI_WAIT_INTERVAL=0 CI_WAIT_EMPTY_GRACE=1

seq_reset() { find "$TMP/seq" -type f -delete; }
put() { echo "$2" > "$TMP/seq/$1.json"; }
ok='{"name":"test","status":"COMPLETED","conclusion":"SUCCESS"}'
ok2='{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}'
bad='{"name":"lint","status":"COMPLETED","conclusion":"FAILURE"}'
run='{"name":"test","status":"IN_PROGRESS","conclusion":""}'
wrap() { echo "{\"statusCheckRollup\":[$1]}"; }
CW="$REPO/bin/ci-wait"

echo "-- all success"
seq_reset; put 1 "$(wrap "$ok,$ok2")"
rc=0; "$CW" 5 > "$TMP/out" || rc=$?
check "exit 0" "[ $rc -eq 0 ]"
check "prints each check" "grep -q '^test: success' '$TMP/out' && grep -q '^lint: success' '$TMP/out'"

echo "-- one failure"
seq_reset; put 1 "$(wrap "$ok,$bad")"
rc=0; "$CW" 5 > "$TMP/out" || rc=$?
check "exit 1" "[ $rc -eq 1 ]"
check "prints failure" "grep -q '^lint: failure' '$TMP/out'"

echo "-- empty then success"
seq_reset; put 1 "$(wrap "")"; put 2 "$(wrap "")"; put 3 "$(wrap "$ok")"
rc=0; CI_WAIT_EMPTY_GRACE=30 "$CW" 5 -R o/r > "$TMP/out" || rc=$?
check "exit 0" "[ $rc -eq 0 ]"

echo "-- running then success"
seq_reset; put 1 "$(wrap "$run")"; put 2 "$(wrap "$ok")"
rc=0; "$CW" 5 > "$TMP/out" || rc=$?
check "waits for completion, exit 0" "[ $rc -eq 0 ]"

echo "-- never any checks"
seq_reset; put 1 "$(wrap "")"
rc=0; "$CW" 5 > "$TMP/out" 2>/dev/null || rc=$?
check "exit 1 after grace" "[ $rc -eq 1 ]"

echo "-- timeout"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_TIMEOUT=0 "$CW" 5 > "$TMP/out" 2>/dev/null || rc=$?
check "exit 1 on timeout" "[ $rc -eq 1 ]"

cat > "$TMP/hintbin/gh" <<'FAKE'
#!/bin/bash
echo "hint: use gh event listen instead of polling" >&2
[ -f "$FAKE_SEQ/fail" ] && { echo "gh: HTTP 502 from api" >&2; exit 1; }
n=$(( $(cat "$FAKE_SEQ/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_SEQ/count"
f="$FAKE_SEQ/$n.json"
[ -f "$f" ] || f=$(ls "$FAKE_SEQ"/*.json | sort -V | tail -1)
cat "$f"
FAKE
chmod +x "$TMP/hintbin/gh"

echo "-- gh prints a hint on stderr each poll"
seq_reset; put 1 "$(wrap "$run")"; put 2 "$(wrap "$run")"; put 3 "$(wrap "$ok")"
rc=0; PATH="$TMP/hintbin:$PATH" "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
check "exit 0 after the hinted polls" "[ $rc -eq 0 ]"
check "gh's hint never reaches the caller" "! grep -q 'hint:' '$TMP/err'"

echo "-- a failed fetch keeps gh's own error"
seq_reset; put 1 "$(wrap "$ok")"; : > "$TMP/seq/fail"
rc=0; PATH="$TMP/hintbin:$PATH" "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
check "exit 2 on a failed fetch" "[ $rc -eq 2 ]"
check "the failed fetch shows gh's error" "grep -q 'HTTP 502' '$TMP/err'"

mkdir "$TMP/rlbin"
cat > "$TMP/rlbin/gh" <<'FAKE'
#!/bin/bash
if [ "$1" = api ]; then
  [ -f "$FAKE_SEQ/rl_fail" ] && { echo "gh: rate_limit lookup failed" >&2; exit 1; }
  echo "{\"resources\":{\"graphql\":{\"reset\":$(cat "$FAKE_SEQ/reset")}}}"
  exit 0
fi
n=$(( $(cat "$FAKE_SEQ/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$FAKE_SEQ/count"
[ -f "$FAKE_SEQ/$n.err" ] && { cat "$FAKE_SEQ/$n.err" >&2; exit 1; }
f="$FAKE_SEQ/$n.json"
[ -f "$f" ] || f=$(ls "$FAKE_SEQ"/*.json | sort -V | tail -1)
cat "$f"
FAKE
chmod +x "$TMP/rlbin/gh"

primary='gh: API rate limit exceeded for user ID 1. (HTTP 403)'
secondary='gh: You have exceeded a secondary rate limit. (HTTP 403)'
put_err() { echo "$2" > "$TMP/seq/$1.err"; }
set_reset() { echo "$(( $(date +%s) + $1 ))" > "$TMP/seq/reset"; }
RL() { PATH="$TMP/rlbin:$PATH" "$CW" 5 > "$TMP/out" 2> "$TMP/err"; }

echo "-- primary rate limit resets inside the timeout"
seq_reset; put_err 1 "$primary"; put 2 "$(wrap "$ok")"; set_reset 2
rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
check "exit 0 after the reset" "[ $rc -eq 0 ]"
check "says it is waiting" "grep -q '^ci-wait: rate limited, waiting until 20[0-9-]*T[0-9:]*Z\$' '$TMP/err'"
check "the rate limit text is not echoed" "! grep -q 'API rate limit' '$TMP/err'"
check "prints the checks" "grep -q '^test: success' '$TMP/out'"

echo "-- primary rate limit resets after the timeout"
seq_reset; put_err 1 "$primary"; put 2 "$(wrap "$ok")"; set_reset 100
rc=0; start=$(date +%s); CI_WAIT_TIMEOUT=2 RL || rc=$?; took=$(( $(date +%s) - start ))
check "exit 1" "[ $rc -eq 1 ]"
check "timed out line names the reset" "grep -q '^ci-wait: timed out after 2s (rate limited until 20[0-9-]*T[0-9:]*Z)\$' '$TMP/err'"
check "returns inside the timeout window" "[ $took -ge 2 ] && [ $took -lt 10 ]"

echo "-- secondary rate limit waits then polls again"
seq_reset; put_err 1 "$secondary"; put 2 "$(wrap "$ok")"
rc=0; CI_WAIT_TIMEOUT=30 CI_WAIT_SECONDARY_WAIT=1 RL || rc=$?
check "exit 0" "[ $rc -eq 0 ]"
check "says it is waiting" "grep -q '^ci-wait: rate limited, waiting until' '$TMP/err'"

echo "-- secondary rate limit past the timeout"
seq_reset; put_err 1 "$secondary"; put 2 "$(wrap "$ok")"
rc=0; CI_WAIT_TIMEOUT=2 RL || rc=$?
check "exit 1 with the timed out line" "[ $rc -eq 1 ] && grep -q 'timed out after 2s (rate limited until' '$TMP/err'"

echo "-- rate limit lookup fails"
seq_reset; put_err 1 "$primary"; : > "$TMP/seq/rl_fail"; set_reset 2
rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
check "exit 2" "[ $rc -eq 2 ]"
check "both errors shown" "grep -q 'API rate limit exceeded' '$TMP/err' && grep -q 'rate_limit lookup failed' '$TMP/err'"

echo "-- rate limit response has no graphql reset"
seq_reset; put_err 1 "$primary"; echo null > "$TMP/seq/reset"
rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
check "exit 2 naming the missing reset" "[ $rc -eq 2 ] && grep -q 'no graphql reset time' '$TMP/err' && grep -q 'API rate limit exceeded' '$TMP/err'"

echo "-- reset already passed"
seq_reset; put_err 1 "$primary"; put 2 "$(wrap "$ok")"; set_reset -5
rc=0; start=$(date +%s); CI_WAIT_TIMEOUT=30 RL || rc=$?; took=$(( $(date +%s) - start ))
check "polls again at once and exits 0" "[ $rc -eq 0 ] && [ $took -lt 3 ]"

echo "-- already exceeded wording"
seq_reset; put_err 1 'gh: GraphQL: API rate limit already exceeded for user ID 1.'; put 2 "$(wrap "$ok")"; set_reset -5
rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
check "treated as a rate limit, exit 0" "[ $rc -eq 0 ] && grep -q '^ci-wait: rate limited, waiting until' '$TMP/err'"

echo "-- still limited after the reset time"
seq_reset; put_err 1 "$primary"; put_err 2 "$primary"; put_err 3 "$primary"; put 4 "$(wrap "$ok")"; set_reset -5
rc=0; start=$(date +%s); CI_WAIT_INTERVAL=1 CI_WAIT_TIMEOUT=30 RL || rc=$?; took=$(( $(date +%s) - start ))
check "pauses at least the poll interval between limited polls" "[ $rc -eq 0 ] && [ $took -ge 3 ] && [ \$(cat '$TMP/seq/count') -eq 4 ]"

echo "-- rate limited with the timeout already spent"
seq_reset; put_err 1 "$primary"; put 2 "$(wrap "$ok")"; set_reset 100
rc=0; CI_WAIT_TIMEOUT=0 RL || rc=$?
check "exit 1 without waiting" "[ $rc -eq 1 ] && grep -q 'timed out after 0s (rate limited until' '$TMP/err'"

echo "-- other gh error is unchanged"
seq_reset; put_err 1 "gh: HTTP 502 from api"
rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
check "exit 2" "[ $rc -eq 2 ]"
check "stderr is gh's error then the failure line" "[ \"\$(cat '$TMP/err')\" = \"\$(printf 'gh: HTTP 502 from api\nci-wait: failed to fetch checks for PR 5')\" ]"

echo "-- limit persists after a past reset, to the timeout"
seq_reset; for i in 1 2 3 4 5 6 7 8; do put_err $i "$primary"; done; put 9 "$(wrap "$ok")"; set_reset -5
rc=0; start=$(date +%s); CI_WAIT_INTERVAL=1 CI_WAIT_TIMEOUT=2 RL || rc=$?; took=$(( $(date +%s) - start ))
check "exit 1 at the timeout, not at the first good poll" "[ $rc -eq 1 ] && [ $took -ge 2 ] && [ $took -lt 5 ]"
check "timed out line says the reported reset has passed" "grep -q '^ci-wait: timed out after 2s (still rate limited after the reported reset 20[0-9-]*T[0-9:]*Z)\$' '$TMP/err'"

echo "-- poll interval longer than the time left"
seq_reset; for i in 1 2 3; do put_err $i "$primary"; done; put 4 "$(wrap "$ok")"; set_reset -5
rc=0; start=$(date +%s); CI_WAIT_INTERVAL=6 CI_WAIT_TIMEOUT=2 RL || rc=$?; took=$(( $(date +%s) - start ))
check "sleeps only to the timeout, exit 1" "[ $rc -eq 1 ] && [ $took -ge 2 ] && [ $took -lt 5 ] && [ \$(cat '$TMP/seq/count') -eq 1 ]"

echo "-- limit clears before the reported reset"
seq_reset; put_err 1 "$primary"; put 2 "$(wrap "$ok")"; set_reset 100
rc=0; start=$(date +%s); CI_WAIT_LIMIT_RECHECK=1 CI_WAIT_TIMEOUT=30 RL || rc=$?; took=$(( $(date +%s) - start ))
check "polls again after the recheck wait, exit 0" "[ $rc -eq 0 ] && [ $took -lt 10 ] && grep -q '^test: success' '$TMP/out'"

echo "-- rate limited timeout keeps the last check results"
seq_reset; put 1 "$(wrap "$run")"; for i in 2 3 4 5 6; do put_err $i "$primary"; done; set_reset -5
rc=0; CI_WAIT_INTERVAL=1 CI_WAIT_TIMEOUT=2 RL || rc=$?
check "exit 1 with the timed out line" "[ $rc -eq 1 ] && grep -q 'timed out after 2s (still rate limited' '$TMP/err'"
check "prints the last results it read" "grep -q '^test: pending' '$TMP/out'"

echo "-- reset time is not a whole number"
for bad_reset in '"a[0]"' 1.5 -3; do
  seq_reset; put_err 1 "$primary"; echo "$bad_reset" > "$TMP/seq/reset"
  rc=0; CI_WAIT_TIMEOUT=30 RL || rc=$?
  check "reset $bad_reset exits 2 naming it" "[ $rc -eq 2 ] && grep -q 'reset time in the rate limit response is not a whole number' '$TMP/err' && grep -q 'API rate limit exceeded' '$TMP/err'"
done

echo "-- env values must be whole numbers"
for name in CI_WAIT_TIMEOUT CI_WAIT_INTERVAL CI_WAIT_EMPTY_GRACE CI_WAIT_SECONDARY_WAIT CI_WAIT_LIMIT_RECHECK; do
  for value in 1m -1 1.5 'a[0]'; do
    seq_reset; put 1 "$(wrap "$ok")"
    rc=0; env "$name=$value" "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
    check "$name=$value exits 2 naming it" "[ $rc -eq 2 ] && grep -qF 'ci-wait: $name must be a whole number of seconds, got: $value' '$TMP/err' && [ ! -s '$TMP/out' ]"
  done
done
seq_reset; put 1 "$(wrap "$run")"; put 2 "$(wrap "$ok")"
rc=0; CI_WAIT_TIMEOUT=08 CI_WAIT_INTERVAL=00 "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
check "a leading zero is read as decimal" "[ $rc -eq 0 ] && [ ! -s '$TMP/err' ]"

mkdir "$TMP/clockbin"
cat > "$TMP/clockbin/date" <<'FAKE'
#!/bin/bash
if [ "$1" = "+%s" ]; then
  t=$(( $(cat "$FAKE_SEQ/clock" 2>/dev/null || echo 1000000) + 100 ))
  echo "$t" > "$FAKE_SEQ/clock"
  echo "$t"
  exit 0
fi
exec /bin/date "$@"
FAKE
cat > "$TMP/clockbin/sleep" <<'FAKE'
#!/bin/bash
echo "$1" >> "$FAKE_SEQ/sleeps"
exit 0
FAKE
chmod +x "$TMP/clockbin/date" "$TMP/clockbin/sleep"
CAPMSG='ci-wait: capped CI_WAIT_TIMEOUT at 270s for a foreground call; run it with run_in_background and CI_WAIT_BACKGROUND=1 to wait longer'
CLK() { PATH="$TMP/clockbin:$PATH" "$CW" 5 > "$TMP/out" 2> "$TMP/err"; }

echo "-- the default timeout is capped for a foreground call"
seq_reset; put 1 "$(wrap "$run")"
rc=0; env -u CI_WAIT_TIMEOUT -u CI_WAIT_BACKGROUND PATH="$TMP/clockbin:$PATH" "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
check "exit 1, never 0" "[ $rc -eq 1 ]"
check "prints the cap line naming the background form" "grep -qxF '$CAPMSG' '$TMP/err'"
check "times out after 270s" "grep -q '^ci-wait: timed out after 270s\$' '$TMP/err'"
check "still prints the pending check" "grep -q '^test: pending' '$TMP/out'"

echo "-- an explicit large timeout is capped"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_TIMEOUT=900 CLK || rc=$?
check "exit 1 at 270s with the cap line" "[ $rc -eq 1 ] && grep -qxF '$CAPMSG' '$TMP/err' && grep -q 'timed out after 270s' '$TMP/err'"

echo "-- CI_WAIT_BACKGROUND=1 keeps the long timeout"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_BACKGROUND=1 CI_WAIT_TIMEOUT=900 CLK || rc=$?
check "exit 1 at 900s, no cap line" "[ $rc -eq 1 ] && ! grep -q 'capped' '$TMP/err' && grep -q 'timed out after 900s' '$TMP/err'"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_BACKGROUND=1 CLK || rc=$?
check "the default 1200s is kept too" "[ $rc -eq 1 ] && grep -q 'timed out after 1200s' '$TMP/err'"

echo "-- CI_WAIT_BACKGROUND=0 is the foreground default"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_BACKGROUND=0 CI_WAIT_TIMEOUT=900 CLK || rc=$?
check "capped at 270s" "[ $rc -eq 1 ] && grep -q 'timed out after 270s' '$TMP/err'"

echo "-- a timeout at or below the cap is untouched"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_TIMEOUT=270 CLK || rc=$?
check "270 prints no cap line" "[ $rc -eq 1 ] && ! grep -q 'capped' '$TMP/err' && grep -q 'timed out after 270s' '$TMP/err'"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_TIMEOUT=100 CLK || rc=$?
check "100 stays 100" "[ $rc -eq 1 ] && ! grep -q 'capped' '$TMP/err' && grep -q 'timed out after 100s' '$TMP/err'"

echo "-- a capped run that finishes in time still passes"
seq_reset; put 1 "$(wrap "$run")"; put 2 "$(wrap "$ok")"
rc=0; CI_WAIT_TIMEOUT=900 CLK || rc=$?
check "exit 0 and the cap line" "[ $rc -eq 0 ] && grep -qxF '$CAPMSG' '$TMP/err'"

echo "-- a poll interval longer than the time left never sleeps past the cap"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_TIMEOUT=270 CI_WAIT_INTERVAL=600 CLK || rc=$?
check "exit 1 timed out after 270s" "[ $rc -eq 1 ] && grep -q 'timed out after 270s' '$TMP/err'"
check "every sleep is shorter than the interval and inside the cap" "[ -s '$TMP/seq/sleeps' ] && [ \$(sort -n '$TMP/seq/sleeps' | tail -1) -le 270 ]"

echo "-- an empty CI_WAIT_BACKGROUND is foreground"
seq_reset; put 1 "$(wrap "$run")"
rc=0; CI_WAIT_BACKGROUND= CI_WAIT_TIMEOUT=900 CLK || rc=$?
check "capped at 270s" "[ $rc -eq 1 ] && grep -q 'timed out after 270s' '$TMP/err'"

echo "-- an invalid CI_WAIT_BACKGROUND"
for value in yes 2 true; do
  seq_reset; put 1 "$(wrap "$ok")"
  rc=0; env "CI_WAIT_BACKGROUND=$value" "$CW" 5 > "$TMP/out" 2> "$TMP/err" || rc=$?
  check "CI_WAIT_BACKGROUND='$value' exits 2 naming it" "[ $rc -eq 2 ] && grep -qF 'ci-wait: CI_WAIT_BACKGROUND must be 1 or 0, got: $value' '$TMP/err' && [ ! -s '$TMP/out' ]"
done

mv "$TMP" "$HOME/.trash/ci_wait_test.$$" 2>/dev/null || true
exit $fail
