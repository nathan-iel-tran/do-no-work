#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TL="$REPO/bin/token-ledger"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME" "$TMP/fakebin"

SINCE="2026-01-01T00:00:00+00:00"
UNTIL="2026-01-02T00:00:00+00:00"
n=0
fresh() { n=$((n + 1)); P="$TMP/p$n"; mkdir -p "$P/proj"; F="$P/proj/s.jsonl"; : > "$F"; }
run() { rc=0; "$TL" --projects "$P" --since "$SINCE" --until "$UNTIL" "$@" > "$TMP/out" 2> "$TMP/err" || rc=$?; }
ts() { printf '2026-01-%02dT%02d:%02d:%02dZ' $((1 + $1 / 86400)) $(($1 % 86400 / 3600)) $(($1 % 3600 / 60)) $(($1 % 60)); }
asst() {
  local tool='[]'
  if [ -n "${10:-}" ]; then
    tool="[{\"type\":\"tool_use\",\"name\":\"${11:-Bash}\",\"input\":{\"command\":\"${10}\"}}]"
  fi
  printf '{"type":"assistant","requestId":"%s","timestamp":"%s","message":{"id":"m-%s","model":"%s","usage":{"input_tokens":%s,"output_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s,"cache_creation":{"ephemeral_1h_input_tokens":%s}},"content":%s}}\n' \
    "$2" "$(ts "$3")" "$2" "$4" "$5" "$6" "$7" "$8" "$9" "$tool" >> "$1"
}
result() { printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","content":"ok"}]}}\n' "$(ts "$2")" >> "$1"; }
prompt() { printf '{"type":"user","timestamp":"%s","message":{"content":"hello"}}\n' "$(ts "$2")" >> "$1"; }

echo "-- prices to the cent, 1-hour write included"
price() {
  fresh
  asst "$F" r1 100 "$1" "$2" "$2" "$2" "$2" "$3"
  run
  check "$1 costs $4" "grep -Eq '^main +$5 +1 +1 +$4 ' '$TMP/out'"
}
price claude-opus-5-5-20260101 1000000 400000 30.40 opus-5-5
price claude-sonnet-5-5 1000000 400000 15.20 sonnet-5-5
price claude-fable-5-2 1000000 400000 60.60 fable-5-2
price claude-haiku-5-5 2000000 800000 1.53 haiku-5-5

echo "-- unpriced model"
fresh
asst "$F" r1 100 claude-opus-5-6 1000000 1000000 0 0 0
asst "$F" r2 200 claude-opus-5-5 0 1000000 0 0 0
run
check "unpriced model is listed" "grep -q \"unpriced requests (not counted): {'claude-opus-5-6': 1}\" '$TMP/out'"
check "unpriced model is not priced" "grep -q '^total: \$20 over 1 requests' '$TMP/out'"

echo "-- dedupe by requestId, last usage wins, first timestamp wins"
fresh
asst "$F" r1 100 claude-opus-5-5 0 1 0 0 0
asst "$F" r1 90000 claude-opus-5-5 0 1000000 0 0 0
run
check "one call at the last usage, inside the window by its first line" "grep -Eq '^main +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"
fresh
for u in 1 1000000; do
  printf '{"type":"assistant","timestamp":"%s","message":{"id":"same","model":"claude-opus-5-5","usage":{"output_tokens":%s}}}\n' "$(ts 100)" "$u" >> "$F"
done
run
check "message.id is the fallback key" "grep -Eq '^main +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"

echo "-- the same request in two transcripts counts once"
fresh
asst "$F" r1 100 claude-opus-5-5 0 1000000 0 0 0
asst "$P/proj/resumed.jsonl" r1 100 claude-opus-5-5 0 1000000 0 0 0
asst "$P/proj/resumed.jsonl" r2 200 claude-opus-5-5 0 1000000 0 0 0
touch -t 202601011200 "$F"
run
check "a resumed copy is not counted twice" "grep -q '^total: \$40 over 2 requests' '$TMP/out'"

echo "-- runs and calls per run are kept per model"
fresh
asst "$F" r1 100 claude-opus-5-5 0 0 100 0 0
asst "$F" r2 150 claude-opus-5-5 0 0 100 0 0
asst "$F" r3 200 claude-opus-5-5 0 0 100 0 0
asst "$F" r4 250 claude-sonnet-5-5 0 0 100 0 0
run
check "opus row has 1 run of 3 calls" "grep -Eq '^main +opus-5-5 +1 +3 .* +3/3 ' '$TMP/out'"
check "sonnet row has 1 run of 1 call" "grep -Eq '^main +sonnet-5-5 +1 +1 .* +1/1 ' '$TMP/out'"

echo "-- role from meta.json, unknown fallback"
fresh
mkdir -p "$P/proj/sess/subagents"
asst "$P/proj/sess/subagents/agent-a1.jsonl" r1 100 claude-opus-5-5 0 1000000 0 0 0
printf '{"agentType":"reviewer"}' > "$P/proj/sess/subagents/agent-a1.meta.json"
asst "$P/proj/sess/subagents/agent-a2.jsonl" r2 100 claude-opus-5-5 0 1000000 0 0 0
asst "$F" r3 100 claude-opus-5-5 0 1000000 0 0 0
run
check "agentType is the role" "grep -Eq '^reviewer +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"
check "no meta is subagent:unknown" "grep -Eq '^subagent:unknown +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"
check "a top-level transcript is main" "grep -Eq '^main +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"

echo "-- first, miss, incremental and the preceding tool"
fresh
O=claude-opus-5-5
asst "$F" r1 100 $O 0 0 0 1000000 0
asst "$F" r2 300 $O 0 0 0 1000000 0 "ci-wait 5 -R o/r"
result "$F" 700
asst "$F" r3 700 $O 0 0 0 1000000 0
asst "$F" r4 1100 $O 0 0 0 1000000 1000000 "run" Agent
result "$F" 5100
asst "$F" r5 5100 $O 0 0 0 1000000 1000000
run
check "first is the first request" "grep -Eq '^  first +\\$ +5\$' '$TMP/out'"
check "incremental: 5-minute gap, and 400 s gap with a 1-hour write" "grep -Eq '^  incremental +\\$ +13\$' '$TMP/out'"
check "miss: over 300 s, and over 3600 s with a 1-hour write" "grep -Eq '^  miss +\\$ +13\$' '$TMP/out'"
check "miss after ci-wait is classed bash:ci-wait" "grep -Eq '^  bash:ci-wait +\\$ +5\\.0\$' '$TMP/out'"
check "miss after Agent is classed Agent" "grep -Eq '^  Agent +\\$ +8\\.0\$' '$TMP/out'"
check "rebuild by role" "grep -Eq '^  main +\\$ +13\\.0\$' '$TMP/out'"
fresh
asst "$F" r1 100 $O 0 0 0 0 0
prompt "$F" 1000
asst "$F" r2 1000 $O 0 0 0 1000000 0
run
check "a miss after a user message is user-or-notification" "grep -Eq '^  user-or-notification +\\$ +5\\.0\$' '$TMP/out'"

echo "-- hit rate"
fresh
asst "$F" r1 100 $O 100000 0 800000 100000 0
run
check "hit rate is read over read, write and input" "grep -Eq '^main +opus-5-5 +1 +1 +[0-9.]+ +[0-9]+ +[0-9]+ +[0-9]+ +80\\.0 ' '$TMP/out'"

echo "-- window filter"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
asst "$F" r2 90000 $O 0 1000000 0 0 0
run
check "a request after the window is not counted" "grep -q '^total: \$20 over 1 requests' '$TMP/out'"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
touch -t 202001010000 "$F"
run
check "a file last modified before the window is skipped" "grep -q '^total: \$0 over 0 requests' '$TMP/out'"

echo "-- merged PRs"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
run --merged-prs 4
check "--merged-prs N divides the total" "grep -q 'merged PRs 2026-01-01..2026-01-02: 4   \$ per merged PR: 5.00' '$TMP/out'"
run
check "no merged PR line without the option" "! grep -q 'merged PRs' '$TMP/out'"

cat > "$TMP/fakebin/gh" <<'FAKE'
#!/bin/bash
echo "$*" > "$FAKE_GH_DIR/args"
env > "$FAKE_GH_DIR/env"
if [ -f "$FAKE_GH_DIR/fail" ]; then echo "gh: HTTP 502 boom" >&2; exit 4; fi
if [ -f "$FAKE_GH_DIR/big" ]; then printf '[%s]\n' "$(seq 1 1000 | sed 's/.*/{"number":&}/' | paste -sd, -)"; exit 0; fi
echo '[{"number":1},{"number":2},{"number":3},{"number":4},{"number":5}]'
FAKE
chmod +x "$TMP/fakebin/gh"
export FAKE_GH_DIR="$TMP" PATH="$TMP/fakebin:$PATH" AI_AGENT=x CLAUDECODE=1

echo "-- merged PRs auto"
run --merged-prs auto
check "auto counts the PRs gh returns" "grep -q 'merged PRs 2026-01-01..2026-01-02: 5   \$ per merged PR: 4.00' '$TMP/out'"
check "auto asks gh for the author's merged PRs between the window's days" "grep -q 'search prs --merged --author @me --merged-at 2026-01-01..2026-01-02 --limit 1000 --json number' '$TMP/args'"
run --merged-prs auto --until 2026-01-08T00:00:00+00:00
check "auto bounds the gh query by --until" "grep -q -- '--merged-at 2026-01-01..2026-01-08 ' '$TMP/args'"
run --merged-prs auto --until 2026-01-08T05:00:00+10:00
check "auto uses the UTC day of --until" "grep -q -- '--merged-at 2026-01-01..2026-01-07 ' '$TMP/args'"
touch "$TMP/big"
run --merged-prs auto
check "a result at gh's limit is refused" "[ $rc -ne 0 ] && grep -q \"its limit\" '$TMP/err' && ! grep -q '^total:' '$TMP/out'"
rm "$TMP/big"
check "gh runs without AI_AGENT and CLAUDECODE" "! grep -q '^AI_AGENT=' '$TMP/env' && ! grep -q '^CLAUDECODE=' '$TMP/env'"
touch "$TMP/fail"
run --merged-prs auto
check "a gh failure exits non-zero" "[ $rc -ne 0 ]"
check "a gh failure shows gh's own message" "grep -q 'gh: HTTP 502 boom' '$TMP/err'"
check "a gh failure prints no report" "! grep -q '^total:' '$TMP/out'"
rm "$TMP/fail"
run --merged-prs lots
check "a bad --merged-prs value is refused" "[ $rc -ne 0 ]"

echo "-- tsv"
run --merged-prs 4 --tsv
check "tsv header" "grep -q \"^day	total	read	write	output	miss	merged_prs\$\" '$TMP/out'"
check "tsv row" "grep -q \"^2026-01-02	20.00	0.00	0.00	20.00	0.00	4\$\" '$TMP/out'"

echo "-- read only"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
before=$(find "$P" -type f | sort | xargs cksum)
run
check "no file in the projects directory changes" "[ \"\$before\" = \"\$(find '$P' -type f | sort | xargs cksum)\" ]"

echo "-- every tool class is named when a miss follows it"
fresh
i=0
for cmd in "pr-wait-settled 12" "gh pr checks 1 --watch" "sleep 30" "bash tests/run-all.sh" "gh pr view 3" "git status" "ls"; do
  t=$((100 + i * 500))
  asst "$F" "a$i" $t $O 0 0 0 0 0 "$cmd"
  result "$F" $((t + 1))
  asst "$F" "b$i" $((t + 400)) $O 0 0 0 1000000 0
  i=$((i + 1))
done
run
for cls in pr-wait gh-watch sleep test-build gh git other; do
  check "a miss after bash:$cls is attributed to it" "grep -Eq '^  bash:$cls +\\$ +5\\.0\$' '$TMP/out'"
done

echo "-- a command is classed by the command run, not by words inside its arguments"
klass() {
  fresh
  asst "$F" a1 100 $O 0 0 0 0 0 "$1"
  result "$F" 101
  asst "$F" b1 500 $O 0 0 0 1000000 0
  run
  check "'$1' is bash:$2" "grep -Eq '^  bash:$2 +\\$ +5\\.0\$' '$TMP/out'"
}
klass "ci-wait 5 -R o/r" ci-wait
klass "CI_WAIT_TIMEOUT=270 ci-wait 5 -R o/r" ci-wait
klass "cd x && ci-wait 5" ci-wait
klass "env -C /w ci-wait 5" ci-wait
klass "pr-wait-merged 5" pr-wait
klass "git commit -m 'fix ci-wait timeout'" git
klass "grep -n ci-wait bin/ci-wait" other
klass "cat bin/ci-wait" other
klass "git commit -m 'make the test pass'" git
klass "gh pr create --body 'ran pytest'" gh
klass "gh pr checks 1 --watch" gh-watch
klass "echo --watch" other
klass "echo hi; sleep 5" sleep
klass "echo sleep 5" other
klass "bash tests/run-all.sh" test-build
klass "make test" test-build
klass "git -C /w status" git
klass "gh pr view 3" gh
klass "ls" other

echo "-- subagent role is unknown when meta.json is unreadable or invalid"
fresh
mkdir -p "$P/proj/sess/subagents"
S="$P/proj/sess/subagents"
asst "$S/agent-b1.jsonl" r1 100 $O 0 1000000 0 0 0
printf 'not json' > "$S/agent-b1.meta.json"
asst "$S/agent-b2.jsonl" r2 100 $O 0 1000000 0 0 0
mkdir "$S/agent-b2.meta.json"
asst "$S/agent-b3.jsonl" r3 100 $O 0 1000000 0 0 0
printf '[]' > "$S/agent-b3.meta.json"
asst "$S/agent-b4.jsonl" r4 100 $O 0 1000000 0 0 0
printf '{"agentType":5}' > "$S/agent-b4.meta.json"
run
check "four bad meta files give four subagent:unknown calls" "grep -Eq '^subagent:unknown +opus-5-5 +4 +4 +80.00 ' '$TMP/out'"
check "a bad meta file does not fail the run" "[ $rc -eq 0 ] && ! grep -q Traceback '$TMP/err'"

echo "-- --days sets the window back from now"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
printf '{"type":"assistant","requestId":"now1","timestamp":"%s","message":{"id":"m","model":"claude-opus-5-5","usage":{"output_tokens":1000000}}}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$F"
"$TL" --projects "$P" --days 1 > "$TMP/out" 2> "$TMP/err"
check "--days 1 counts only the request from the last day" "grep -q '^total: \$20 over 1 requests' '$TMP/out'"
"$TL" --projects "$P" --days 36500 > "$TMP/out" 2> "$TMP/err"
check "--days 36500 counts both" "grep -q '^total: \$40 over 2 requests' '$TMP/out'"

echo "-- percentiles are nearest rank, per run"
fresh
for j in 1 2 3 4 5 6 7 8 9; do asst "$P/proj/r$j.jsonl" "c$j" 100 $O 0 0 100 0 0; done
for j in $(seq 1 20); do asst "$P/proj/r10.jsonl" "d$j" $((100 + j)) $O 0 0 100 0 0; done
run
check "ten runs of 1,1,1,1,1,1,1,1,1,20 calls: p50 1, p90 1" "grep -Eq '^main +opus-5-5 +10 +29 .* +1/1 ' '$TMP/out'"
fresh
asst "$P/proj/r1.jsonl" e1 100 $O 0 0 10000 0 0
asst "$P/proj/r2.jsonl" e2 100 $O 0 0 200000 0 0
asst "$P/proj/r2.jsonl" e3 110 $O 0 0 5000 0 0
asst "$P/proj/r2.jsonl" e4 120 $O 0 0 5000 0 0
run
check "two runs of 1 and 3 calls: p50 1, p90 3; peak p50 10K, p90 200K; mean first turn 105K" "grep -Eq '^main +opus-5-5 +2 +4 .* +1/3 +10/200 +105\\.0\$' '$TMP/out'"

echo "-- peak and first-turn context follow the model of the row"
fresh
asst "$F" m1 100 $O 0 0 10000 0 0
asst "$F" m2 110 claude-sonnet-5-5 0 0 50000 0 0
asst "$F" m3 120 $O 0 0 30000 0 0
run
check "opus row: 2 calls, peak 30K, first turn 10K" "grep -Eq '^main +opus-5-5 +1 +2 .* +2/2 +30/30 +10\\.0\$' '$TMP/out'"
check "sonnet row: 1 call, peak 50K, first turn 50K" "grep -Eq '^main +sonnet-5-5 +1 +1 .* +1/1 +50/50 +50\\.0\$' '$TMP/out'"

echo "-- transcript lines that are not JSON are counted and reported"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
printf 'not json\n{broken\n\n' >> "$F"
asst "$F" r2 200 $O 0 1000000 0 0 0
run
check "the other lines still count" "grep -q '^total: \$40 over 2 requests' '$TMP/out'"
check "two non-JSON lines are reported, the blank one is not" "grep -q '^skipped transcript lines: 2 not JSON, 0 assistant usage without request id or timestamp\$' '$TMP/out'"
fresh
printf '{"type":"assistant","timestamp":"%s","message":{"model":"claude-opus-5-5","usage":{"output_tokens":5}}}\n' "$(ts 100)" >> "$F"
run
check "usage with no request id is reported" "grep -q '^skipped transcript lines: 0 not JSON, 1 assistant usage' '$TMP/out'"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
run
check "a clean transcript reports no skipped lines" "! grep -q 'skipped' '$TMP/out'"

echo "-- a malformed line is an error that names the file"
badline() {
  fresh
  printf '%s\n' "$1" >> "$F"
  run
  check "$2" "[ $rc -ne 0 ] && grep -q 's.jsonl line 1: $3' '$TMP/err' && ! grep -q Traceback '$TMP/err' && ! grep -q '^total:' '$TMP/out'"
}
badline '[]' "a JSON array line" "not a JSON object"
badline '1' "a JSON number line" "not a JSON object"
badline '{"type":"assistant","message":"x"}' "a string assistant message" "message is not an object"
badline '{"type":"user","message":"x"}' "a string user message" "message is not an object"
badline '{"type":"assistant","requestId":"r","timestamp":"n/a","message":{"usage":{"output_tokens":1}}}' "a bad timestamp" "bad timestamp"
badline '{"type":"assistant","requestId":"r","timestamp":5,"message":{"usage":{"output_tokens":1}}}' "a numeric timestamp" "bad timestamp"
badline '{"type":"assistant","requestId":"r","timestamp":"2026-01-01T00:01:00Z","message":{"usage":"x"}}' "a string usage" "usage is not an object"
badline '{"type":"assistant","requestId":"r","timestamp":"2026-01-01T00:01:00Z","message":{"usage":{"output_tokens":"5"}}}' "a string token count" "usage output_tokens is not a number"
badline '{"type":"assistant","requestId":["r"],"timestamp":"2026-01-01T00:01:00Z","message":{"usage":{"output_tokens":1}}}' "a list request id" "request id is not a string"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":"oops"},{"type":"tool_use","name":["x"],"input":{"command":5}}]}}' >> "$F"
asst "$F" r2 200 $O 0 1000000 0 0 0
run
check "tool calls with odd shapes do not fail the run" "[ $rc -eq 0 ] && grep -q '^total: \$40 over 2 requests' '$TMP/out'"

echo "-- the subagents directory is found by position under the projects directory"
P="$TMP/subagents/q"
mkdir -p "$P/proj"
F="$P/proj/s.jsonl"
: > "$F"
asst "$F" r1 100 $O 0 1000000 0 0 0
run
check "a projects path with a subagents component is still role main" "grep -Eq '^main +opus-5-5 +1 +1 +20.00 ' '$TMP/out'"

echo "-- bad options are usage errors"
fresh
asst "$F" r1 100 $O 0 1000000 0 0 0
usage_error() {
  run "$@"
  check "$* is a usage error" "[ $rc -eq 2 ] && grep -q '^usage:' '$TMP/err' && ! grep -q Traceback '$TMP/err' && ! grep -q '^total:' '$TMP/out'"
}
usage_error --since yesterday
usage_error --until 2026-13-45
usage_error --since 2026-01-03T00:00:00+00:00
usage_error --days 0
usage_error --days abc
usage_error --days nan
usage_error --days 1e30
usage_error --projects "$TMP/missing"

exit $fail
