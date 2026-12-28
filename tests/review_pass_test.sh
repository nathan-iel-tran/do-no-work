#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >> "$GH_LOG"
case "$1 $2" in
  "pr view") [ -z "${GH_VIEW_FAIL:-}" ] || exit 1; printf '%s\n' "$HEAD_SHA" ;;
  "pr comment") [ -z "${GH_COMMENT_FAIL:-}" ] || exit 1; cat > "$TMP_DIR/comment" ;;
  api*) [ -z "${GH_API_FAIL:-}" ] || exit 1 ;;
esac
exit 0
FAKE
export PATH="$TMP/bin:$PATH" TMP_DIR="$TMP" GH_LOG="$TMP/gh.log"
HEAD=0123456789abcdef0123456789abcdef01234567
OLD=ffffffffffffffffffffffffffffffffffffffff
AGENT=a1b2c3d4e5f6a7b8c
export HEAD_SHA=$HEAD
RP="$REPO/bin/review-pass"

run() { : > "$GH_LOG"; rm -f "$TMP/comment"; rc=0; "$RP" "$@" > "$TMP/out" 2> "$TMP/err" || rc=$?; }
export DNW_TRANSCRIPT_ROOT="$TMP/transcripts"
mkagent() {
  local d="$DNW_TRANSCRIPT_ROOT/proj/sess/subagents"
  mkdir -p "$d"
  printf '{"agentType":"%s","finished":true}\n' "$2" > "$d/agent-$1.meta.json"
  {
    jq -cn '{type:"assistant",message:{content:[{type:"tool_use",name:"Read"}]}}'
    jq -cn --rawfile t "$3" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'
    jq -cn '{type:"user",message:{content:[{type:"tool_result"}]}}'
  } > "$d/agent-$1.jsonl"
}
verdict() { printf '%b' "$1" > "$TMP/v.md"; mkagent "$AGENT" reviewer "$TMP/v.md"; }
nothing_posted() { ! grep -qE 'api|comment' "$GH_LOG"; }
SL="Review scope: full"
HL="$SL\nReviewed head: $HEAD"

echo "-- PASS on the current head"
verdict "Looked fine.\n$HL\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "exit 0" "[ $rc -eq 0 ]"
check "posts a success status on the sha" "grep -q \"api repos/o/r/statuses/$HEAD .*state=success\" '$GH_LOG' && grep -q 'context=independent-review' '$GH_LOG'"
check "posts the verdict as a PR comment" "grep -q 'VERDICT: PASS' '$TMP/comment' && grep -q 'Looked fine' '$TMP/comment'"
check "only success is ever posted" "! grep -qE 'state=(failure|error|pending)' '$GH_LOG'"
check "status description names the head and the reviewer id" "grep -q \"description=independent reviewer PASS on ${HEAD:0:12} by $AGENT\" '$GH_LOG'"
check "comment starts with the head and the reviewer id" "[ \"\$(head -n 1 '$TMP/comment')\" = 'Independent review PASS on ${HEAD:0:12} by reviewer $AGENT' ]"

echo "-- BLOCK"
verdict "Bug on line 3.\n$HL\nVERDICT: BLOCK\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "exit 1" "[ $rc -eq 1 ]"
check "nothing posted" "nothing_posted"

echo "-- last verdict wins"
verdict "$HL\nVERDICT: PASS\nthen found more\nVERDICT: BLOCK\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "PASS then BLOCK refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "VERDICT: BLOCK\nre-reviewed\n$HL\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "BLOCK then PASS posts" "[ $rc -eq 0 ]"

echo "-- no verdict line"
verdict "$HL\nlooks good to me\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "refuses and posts nothing" "[ $rc -eq 1 ] && nothing_posted"
verdict "$HL\nI would say VERDICT: PASS maybe\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a verdict mid-sentence does not count" "[ $rc -eq 1 ]"

for bad in 'VERDICT PASS' ' VERDICT: PASS' 'VERDICT: PASS ' 'VERDICT:PASS' 'verdict: PASS' 'VERDICT: PASS maybe'; do
  verdict "$HL\n$bad\n"
  run o/r 5 $HEAD "$TMP/v.md" $AGENT
  check "refuses the form '$bad'" "[ $rc -eq 1 ] && nothing_posted"
done
verdict "$HL\nVERDICT: PASS\nVERDICT PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a later malformed verdict line refuses" "[ $rc -eq 1 ]"

echo "-- the verdict names the head it reviewed"
verdict "Looked fine.\n$SL\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "no head line refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted"
check "says which line is missing" "grep -q 'Reviewed head' '$TMP/err'"
verdict "$SL\nReviewed head: $OLD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a verdict written for an earlier head cannot pass the current one" "[ $rc -eq 1 ] && nothing_posted"
verdict "$SL\nReviewed head: ${HEAD:0:12}\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "an abbreviated head line refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "$SL\nReviewed head: $HEAD (rebased)\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "trailing text on the head line refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "$SL\n Reviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a head line with leading space refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "$SL\nreviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a lower-case head line is not a head line" "[ $rc -eq 1 ] && nothing_posted"
verdict "$SL\nReviewed head: $OLD\nre-reviewed after the push\nReviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "the last head line wins: current last posts" "[ $rc -eq 0 ]"
verdict "$SL\nReviewed head: $HEAD\nlater text\nReviewed head: $OLD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "the last head line wins: old last refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "$HL\nVERDICT: PASS\n"
cp "$TMP/v.md" "$TMP/v-for-old-head.md"
HEAD_SHA=$OLD run o/r 5 $OLD "$TMP/v-for-old-head.md" $AGENT
check "the same file cannot be replayed on a later head" "[ $rc -eq 1 ] && nothing_posted"

echo "-- the verdict is a full-diff review"
verdict "Review scope: delta since $OLD\nReviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a delta verdict on the current head refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted"
check "says which line is wrong" "grep -q 'Review scope' '$TMP/err'"
verdict "Reviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "no scope line refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted"
for bad in 'Review scope: full (delta)' ' Review scope: full' 'review scope: full' 'Review scope: partial'; do
  verdict "$bad\nReviewed head: $HEAD\nVERDICT: PASS\n"
  run o/r 5 $HEAD "$TMP/v.md" $AGENT
  check "refuses the scope form '$bad'" "[ $rc -eq 1 ] && nothing_posted"
done
verdict "Review scope: full\nReview scope: delta since $OLD\nReviewed head: $HEAD\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "the last scope line wins: delta last refuses" "[ $rc -eq 1 ] && nothing_posted"
verdict "$HL\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "a full verdict on the current head posts" "[ $rc -eq 0 ]"

echo "-- stale sha"
verdict "$HL\nVERDICT: PASS\n"
run o/r 5 $OLD "$TMP/v.md" $AGENT
check "exit 1" "[ $rc -eq 1 ]"
check "nothing posted" "nothing_posted"
check "says why" "grep -q 'head' '$TMP/err'"
run o/r 5 0123456 "$TMP/v.md" $AGENT
check "an abbreviated sha is refused" "[ $rc -eq 2 ]"

echo "-- the reviewer agent id"
run o/r 5 $HEAD "$TMP/v.md"
check "no id exits 2, nothing posted" "[ $rc -eq 2 ] && nothing_posted"
check "usage names the id" "grep -q 'reviewer-agent-id' '$TMP/err'"
for bad in abc 'a b c d e f' 'a/b/c/d/e/f' 'agent;id-123456' "$(printf 'a%.0s' $(seq 1 65))"; do
  run o/r 5 $HEAD "$TMP/v.md" "$bad"
  check "bad id '${bad:0:20}' exits 2, nothing posted" "[ $rc -eq 2 ] && nothing_posted"
done
mkagent a_B-9xyz reviewer "$TMP/v.md"
run o/r 5 $HEAD "$TMP/v.md" a_B-9xyz
check "an id with letters, digits, underscore and dash posts" "[ $rc -eq 0 ] && grep -q 'by a_B-9xyz' '$GH_LOG'"

echo "-- the reviewer is a reviewer card agent whose report is the verdict"
verdict "$HL\nVERDICT: PASS\n"
run o/r 5 $HEAD "$TMP/v.md" zzzzzzzzzzzz
check "an unknown reviewer id refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted && grep -q 'no transcript' '$TMP/err'"
mkagent b1b2b3b4b5b6b7b8b implementer "$TMP/v.md"
run o/r 5 $HEAD "$TMP/v.md" b1b2b3b4b5b6b7b8b
check "an implementer agent id refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted && grep -q 'not a reviewer' '$TMP/err'"
printf '%b' "$HL\nVERDICT: BLOCK\n" > "$TMP/other.md"
mkagent c1c2c3c4c5c6c7c8c reviewer "$TMP/other.md"
run o/r 5 $HEAD "$TMP/v.md" c1c2c3c4c5c6c7c8c
check "a file the reviewer's report does not carry refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted && grep -q 'does not match' '$TMP/err'"
printf '%b' "Review scope: delta since $OLD\nReviewed head: $HEAD\nVERDICT: PASS\n" > "$TMP/other.md"
mkagent c1c2c3c4c5c6c7c8c reviewer "$TMP/other.md"
run o/r 5 $HEAD "$TMP/v.md" c1c2c3c4c5c6c7c8c
check "a report with another scope refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted"
printf '%b' "$SL\nReviewed head: $OLD\nVERDICT: PASS\n" > "$TMP/other.md"
mkagent c1c2c3c4c5c6c7c8c reviewer "$TMP/other.md"
run o/r 5 $HEAD "$TMP/v.md" c1c2c3c4c5c6c7c8c
check "a report for another head refuses, nothing posted" "[ $rc -eq 1 ] && nothing_posted"
printf '{"agentType":"reviewer","finished":true}\n' > "$DNW_TRANSCRIPT_ROOT/proj/sess/subagents/agent-d1d2d3d4d5d6d7d8d.meta.json"
run o/r 5 $HEAD "$TMP/v.md" d1d2d3d4d5d6d7d8d
check "a reviewer with no transcript file refuses" "[ $rc -eq 1 ] && nothing_posted"
mkhandback() {
  local d="$DNW_TRANSCRIPT_ROOT/proj/sess/subagents"
  printf '{"agentType":"reviewer","finished":%s}\n' "$3" > "$d/agent-$1.meta.json"
  {
    jq -cn --rawfile t "$TMP/v.md" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'
    jq -cn --rawfile t "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:"SubagentHandback",input:{message:$t}}]}}'
  } > "$d/agent-$1.jsonl"
}
mkhandback g1g2g3g4g5g6g7g8g "$TMP/v.md" true
run o/r 5 $HEAD "$TMP/v.md" g1g2g3g4g5g6g7g8g
check "a report delivered by SubagentHandback posts" "[ $rc -eq 0 ]"
printf '%b' "$HL\nVERDICT: BLOCK\n" > "$TMP/other.md"
mkhandback g1g2g3g4g5g6g7g8g "$TMP/other.md" true
run o/r 5 $HEAD "$TMP/v.md" g1g2g3g4g5g6g7g8g
check "a draft PASS text then a BLOCK hand-back refuses" "[ $rc -eq 1 ] && nothing_posted"
mkhandback g1g2g3g4g5g6g7g8g "$TMP/v.md" false
run o/r 5 $HEAD "$TMP/v.md" g1g2g3g4g5g6g7g8g
check "a reviewer that has not finished refuses" "[ $rc -eq 1 ] && nothing_posted && grep -q 'not finished' '$TMP/err'"
run o/r 5 $HEAD "$TMP/v.md" agent-$AGENT
check "the agent- prefix on the id is accepted" "[ $rc -eq 0 ]"

echo "-- usage and failures"
run o/r 5 $HEAD
check "missing args exit 2" "[ $rc -eq 2 ]"
run o/r x $HEAD "$TMP/v.md" $AGENT
check "non-numeric PR exits 2" "[ $rc -eq 2 ]"
run o/r 5 $HEAD "$TMP/missing.md" $AGENT
check "missing verdict file exits 2" "[ $rc -eq 2 ]"
GH_VIEW_FAIL=1 run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "head lookup failure exits 2, nothing posted" "[ $rc -eq 2 ] && nothing_posted"
GH_COMMENT_FAIL=1 run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "comment failure exits 2 and posts no status" "[ $rc -eq 2 ] && ! grep -q 'api' '$GH_LOG'"
GH_API_FAIL=1 run o/r 5 $HEAD "$TMP/v.md" $AGENT
check "status failure exits 2" "[ $rc -eq 2 ]"

echo "-- the reviewer card"
check "the card asks for the head line before the verdict" "grep -q 'Reviewed head: <that full 40-character sha' '$REPO/claude/agents/reviewer.md' && grep -q 'just before the verdict' '$REPO/claude/agents/reviewer.md'"

check "the card asks for the three closing lines" "grep -q 'Review scope: full' '$REPO/claude/agents/reviewer.md' && grep -q 'Review scope: delta since' '$REPO/claude/agents/reviewer.md'"

[ "$fail" -eq 0 ]
