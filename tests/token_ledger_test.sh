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
# asst FILE REQID SECONDS MODEL INPUT OUTPUT READ WRITE WRITE_1H [TOOL_COMMAND [TOOL_NAME]]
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
check "--merged-prs N divides the total" "grep -q 'merged PRs in window: 4   \$ per merged PR: 5.00' '$TMP/out'"
run
check "no merged PR line without the option" "! grep -q 'merged PRs' '$TMP/out'"

cat > "$TMP/fakebin/gh" <<'FAKE'
#!/bin/bash
echo "$*" > "$FAKE_GH_DIR/args"
env > "$FAKE_GH_DIR/env"
if [ -f "$FAKE_GH_DIR/fail" ]; then echo "gh: HTTP 502 boom" >&2; exit 4; fi
echo '[{"number":1},{"number":2},{"number":3},{"number":4},{"number":5}]'
FAKE
chmod +x "$TMP/fakebin/gh"
export FAKE_GH_DIR="$TMP" PATH="$TMP/fakebin:$PATH" AI_AGENT=x CLAUDECODE=1

echo "-- merged PRs auto"
run --merged-prs auto
check "auto counts the PRs gh returns" "grep -q 'merged PRs in window: 5   \$ per merged PR: 4.00' '$TMP/out'"
check "auto asks gh for the author's merged PRs since the window start" "grep -q 'search prs --merged --author @me --merged-at >=2026-01-01 --limit 1000 --json number' '$TMP/args'"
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

exit $fail
