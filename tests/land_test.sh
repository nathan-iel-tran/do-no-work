#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND="$REPO/claude/skills/land/land.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME" "$tmp/bin" "$tmp/fake"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567
OLD=fedcba9876543210fedcba9876543210fedcba98

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_DIR/calls"
[ -f "$FAKE_DIR/hint" ] && echo "hint: if you need to wait for this pull request, use gh event listen" >&2
[ -f "$FAKE_DIR/gh.fail" ] && { echo "gh: boom (HTTP 500)" >&2; exit 1; }
case "$1 $2" in
  "pr view")
    [ -f "$FAKE_DIR/view.fail" ] && { echo "HTTP 502" >&2; exit 1; }
    case "$*" in
      *mergeCommit*) echo 'aaaabbbbccccddddeeeeffff0000111122223333' ;;
      *)
        n=$(cat "$FAKE_DIR/view.reads" 2>/dev/null || echo 0)
        echo $((n + 1)) > "$FAKE_DIR/view.reads"
        if [ "$n" -lt "$(cat "$FAKE_DIR/unknown.reads" 2>/dev/null || echo 0)" ]; then
          jq '.mergeStateStatus = "UNKNOWN" | .headRefOid = "fedcba9876543210fedcba9876543210fedcba98" | .labels = [] | .statusCheckRollup = []' "$FAKE_DIR/view.json"
        else
          cat "$FAKE_DIR/view.json"
        fi ;;
    esac
    exit 0 ;;
  "pr edit"|"pr merge"|"pr comment") echo "WRITE $*" >> "$FAKE_DIR/writes"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) [ -f "$FAKE_DIR/graphql.fail" ] && exit 1; cat "$FAKE_DIR/mq.json" ;;
  *pulls/*/files*) [ -f "$FAKE_DIR/files.fail" ] && exit 1; cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) [ -f "$FAKE_DIR/events.fail" ] && exit 1; cat "$FAKE_DIR/events.json" ;;
  *check-runs/*/annotations*)
    id=$(sed -E 's#.*check-runs/([0-9]+)/annotations.*#\1#' <<<"$*")
    [ -f "$FAKE_DIR/ann-$id.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/ann-$id.json" ;;
  *contents/.github/review-policy.json*)
    [ -f "$FAKE_DIR/policy.500" ] && { echo "gh: Server Error (HTTP 500)" >&2; exit 1; }
    ref=${2##*\?ref=}
    [ -f "$FAKE_DIR/policy-$ref.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/policy-$ref.json" ;;
  *) echo "WRITE $*" >> "$FAKE_DIR/writes"; exit 1 ;;
esac
GH
cat > "$tmp/bin/pr-wait-merged" <<'W'
#!/bin/bash
echo "pr-wait-merged $*" >> "$FAKE_DIR/calls"
code=$(cat "$FAKE_DIR/wait.code" 2>/dev/null || echo 0)
[ "$code" = 0 ] && echo "pr-wait-merged: $1#$2 merged" || echo "pr-wait-merged: $1#$2 was dequeued and is still open (not merged)" >&2
exit "$code"
W
cat > "$tmp/bin/dnw-apply" <<'A'
#!/bin/bash
echo "dnw-apply $*" >> "$FAKE_DIR/calls"
echo "fast-forwarded"
echo "dnw-doctor: 41 ok, 0 fail"
exit "$(cat "$FAKE_DIR/apply.code" 2>/dev/null || echo 0)"
A
chmod +x "$tmp/bin/gh" "$tmp/bin/pr-wait-merged" "$tmp/bin/dnw-apply"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
hasnt() { case "$OUT" in *"$2"*) bad "$1" "unexpected '$2' in: $OUT" ;; *) ok "$1" ;; esac; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$2" ] && ok "$1" || bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'"; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2"; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"},{"__typename":"StatusContext","context":"independent-review","state":"SUCCESS"}]'

view() {
  jq -n --arg sha "$SHA" --argjson labels "$1" --argjson checks "${2:-$GREEN}" --arg ms "${3:-CLEAN}" \
    --arg br "${4:-feat-1-thing}" --argjson draft "${5:-false}" --arg st "${6:-OPEN}" \
    --argjson cf "$(jq length "$FAKE_DIR/files.json" 2>/dev/null || echo 1)" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:$st,isDraft:$draft,headRefOid:$sha,headRefName:$br,baseRefName:"main",mergeStateStatus:$ms,labels:($labels|map({name:.})),statusCheckRollup:$checks,changedFiles:$cf}' > "$FAKE_DIR/view.json"
}
changed_files() { jq --argjson n "$1" '.changedFiles = $n' "$FAKE_DIR/view.json" > "$FAKE_DIR/view.tmp" && mv "$FAKE_DIR/view.tmp" "$FAKE_DIR/view.json"; }
files() { jq -n --argjson f "$1" '$f' > "$FAKE_DIR/files.json"; changed_files "$(jq length "$FAKE_DIR/files.json")"; }
reset() {
  rm -f "$FAKE_DIR"/*
  view '["REVIEWED"]'
  files '[{"filename":"docs/app.md"}]'
  echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
  echo '{"data":{"repository":{"mergeQueue":null}}}' > "$FAKE_DIR/mq.json"
}
RID=a1b2c3d4e5f6a7b8c
export DNW_TRANSCRIPT_ROOT="$tmp/transcripts"
mkagent() {
  local d="$DNW_TRANSCRIPT_ROOT/proj/sess/subagents"
  mkdir -p "$d"
  printf '{"agentType":"%s","finished":true}\n' "$2" > "$d/agent-$1.meta.json"
  {
    jq -cn '{type:"user",message:{role:"user",content:"review it"}}'
    jq -cn '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"Read"}]}}'
    jq -cn --rawfile t "$3" '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:$t}]}}'
    jq -cn '{type:"user",message:{role:"user",content:[{type:"tool_result"}]}}'
  } > "$d/agent-$1.jsonl"
}
verdict() {
  printf 'Looks fine.\n%s\nReviewed head: %s\nVERDICT: %s\n' "${3-Review scope: full}" "$1" "$2" > "$tmp/verdict.md"
  mkagent "$RID" reviewer "$tmp/verdict.md"
}
run() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }

reset
run check o/r 7
code "CI REVIEWED: ready" 0
last "CI REVIEWED: last line" "READY $SHA"
has "CI REVIEWED: pinned squash merge" "gh pr merge 7 -R o/r --squash --match-head-commit $SHA"
has "CI REVIEWED: after step" "land.sh after o/r 7"
hasnt "CI REVIEWED: no label step" "--add-label"
[ ! -e "$FAKE_DIR/writes" ] && ok "check writes nothing" || bad "check writes nothing" "$(cat "$FAKE_DIR/writes")"

reset
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
run check o/r 7
code "no CI label, no verdict: needs review" 3
last "needs review line" "NEEDS-REVIEW $SHA"

verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "verdict PASS on head: ready" 0
has "label step" "gh pr edit 7 -R o/r --add-label REVIEWED"
has "merge after label" "--match-head-commit $SHA"
hasnt "other repo: no review-pass" "review-pass"
label_line=$(printf '%s\n' "$OUT" | grep -n -- '--add-label' | cut -d: -f1)
merge_line=$(printf '%s\n' "$OUT" | grep -n -- 'gh pr merge' | cut -d: -f1)
[ "$label_line" -lt "$merge_line" ] && ok "label line before merge line" || bad "label order" "$OUT"
printf '%s\n' "$OUT" | grep -- 'gh pr merge' | grep -q -- '--add-label' && bad "label and merge separate" "$OUT" || ok "label and merge on separate lines"

verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "verdict for old head: refused" 1
has "old head reason" "another head"

verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "verdict BLOCK: refused" 1
has "BLOCK reason" "VERDICT: BLOCK"

reset
view '["needs-human"]'
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "delta verdict PASS on the current head: refused" 1
has "delta verdict reason names the scope" "not Review scope: full"
hasnt "delta verdict is never READY" "READY"

printf 'Looks fine.\nReviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$tmp/noscope.md"
mkagent "$RID" reviewer "$tmp/noscope.md"
run check o/r 7 --verdict "$tmp/noscope.md" --reviewer "$RID"
code "verdict with no scope line: refused" 1
has "missing scope reason" "scope is 'missing'"

for bad in 'Review scope: full (delta)' ' Review scope: full' 'review scope: full' 'Review scope: partial'; do
  verdict "$SHA" PASS "$bad"
  run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
  code "scope line '$bad': refused" 1
done

printf 'Review scope: full\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" "$SHA" > "$tmp/verdict.md"
mkagent "$RID" reviewer "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "the last scope line wins: delta last is refused" 1

reset
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "builder PASS with a reviewer-card id on the exact head: ready" 0
last "builder PASS last line" "READY $SHA"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "agent-$RID"
code "the agent- prefix on the id is accepted" 0
run check o/r 7 --verdict "$tmp/verdict.md"
code "a verdict with no --reviewer id: refused" 1
has "no reviewer id reason" "--reviewer"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "bad id"
code "a malformed reviewer id: refused" 1
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "zzzzzzzzzzzz"
code "an unknown reviewer id: refused" 1
has "unknown reviewer reason" "no transcript"
mkagent "b1b2b3b4b5b6b7b8b" implementer "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer b1b2b3b4b5b6b7b8b
code "a non-reviewer agentType (implementer): refused" 1
has "agentType reason" "not a reviewer"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" > "$tmp/other.md"
mkagent "c1c2c3c4c5c6c7c8c" reviewer "$tmp/other.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer c1c2c3c4c5c6c7c8c
code "verdict text the transcript does not carry (other head): refused" 1
has "mismatch reason" "does not match"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$tmp/other.md"
mkagent "c1c2c3c4c5c6c7c8c" reviewer "$tmp/other.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer c1c2c3c4c5c6c7c8c
code "the transcript says BLOCK, the file says PASS: refused" 1
printf 'Review scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" "$SHA" > "$tmp/other.md"
mkagent "c1c2c3c4c5c6c7c8c" reviewer "$tmp/other.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer c1c2c3c4c5c6c7c8c
code "the transcript says delta, the file says full: refused" 1
mkdir -p "$DNW_TRANSCRIPT_ROOT/proj/sess/subagents"
printf '{"agentType":"reviewer","finished":true}\n' > "$DNW_TRANSCRIPT_ROOT/proj/sess/subagents/agent-d1d2d3d4d5d6d7d8d.meta.json"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer d1d2d3d4d5d6d7d8d
code "a reviewer with no transcript file: refused" 1
printf '{"type":"assistant","message":{"content":[{"type":"tool_use"}]}}\n' > "$DNW_TRANSCRIPT_ROOT/proj/sess/subagents/agent-d1d2d3d4d5d6d7d8d.jsonl"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer d1d2d3d4d5d6d7d8d
code "a reviewer that never wrote a report: refused" 1
verdict "$SHA" PASS
mkhandback() {
  local d="$DNW_TRANSCRIPT_ROOT/proj/sess/subagents"
  printf '{"agentType":"reviewer","finished":%s}\n' "$3" > "$d/agent-$1.meta.json"
  {
    jq -cn --rawfile t "$tmp/verdict.md" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'
    jq -cn --rawfile t "$2" '{type:"assistant",message:{content:[{type:"tool_use",name:"SubagentHandback",input:{message:$t}}]}}'
    jq -cn '{type:"user",message:{content:[{type:"tool_result"}]}}'
  } > "$d/agent-$1.jsonl"
}
mkhandback "g1g2g3g4g5g6g7g8g" "$tmp/verdict.md" true
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer g1g2g3g4g5g6g7g8g
code "a report delivered by SubagentHandback: ready" 0
run report g1g2g3g4g5g6g7g8g
code "report prints the hand-back message" 0
[ "$OUT" = "$(cat "$tmp/verdict.md")" ] && ok "report is the reviewer's own text, verbatim" || bad "report verbatim" "$OUT"
run report b1b2b3b4b5b6b7b8b
code "report refuses a non-reviewer agent" 1
run report zzzzzzzzzzzz
code "report refuses an unknown agent" 1
run report
code "report without an id: usage" 2
printf 'Review scope: full\nReviewed head: %s\nReviewed head x\nVERDICT: PASS\n' "$SHA" > "$tmp/other.md"
mkagent "h1h2h3h4h5h6h7h8h" reviewer "$tmp/other.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer h1h2h3h4h5h6h7h8h
code "a stray 'Reviewed head x' line is the last head line, not exactly the head: refused" 1
printf 'Review scope: full\nReviewed head: %s\nReviewed head x\nVERDICT: PASS\n' "$OLD" > "$tmp/other.md"
mkagent "h1h2h3h4h5h6h7h8h" reviewer "$tmp/other.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer h1h2h3h4h5h6h7h8h
code "a report for another head with a stray line after it: refused" 1
printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" > "$tmp/other.md"
mkagent "i1i2i3i4i5i6i7i8i" reviewer "$tmp/other.md"
printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS\nReviewed head:%s\n' "$OLD" "$SHA" > "$tmp/forged.md"
run check o/r 7 --verdict "$tmp/forged.md" --reviewer i1i2i3i4i5i6i7i8i
code "an old-head PASS with an appended no-space 'Reviewed head:<sha>' line: refused" 1
printf 'Review scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$tmp/other.md"
mkhandback "g1g2g3g4g5g6g7g8g" "$tmp/other.md" true
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer g1g2g3g4g5g6g7g8g
code "a draft PASS text then a BLOCK hand-back: refused" 1
mkhandback "g1g2g3g4g5g6g7g8g" "$tmp/verdict.md" false
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer g1g2g3g4g5g6g7g8g
code "a reviewer that has not finished: refused" 1
has "unfinished reason" "has not finished"
verdict "$SHA" PASS
printf 'x\n%s\n' "$(cat "$tmp/verdict.md")" > "$tmp/padded.md"
mkagent "e1e2e3e4e5e6e7e8e" reviewer "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/padded.md" --reviewer e1e2e3e4e5e6e7e8e
code "extra text around the closing lines is fine when they match: ready" 0
verdict "${SHA:0:12}" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "a short sha in the head line: refused" 1
verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "a reviewer PASS for another head: refused" 1
verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "a reviewer BLOCK: refused" 1
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "a reviewer delta PASS: refused" 1

verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "full verdict PASS on the current head: ready" 0
has "full verdict ready line" "READY $SHA"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE"}]'
run check o/r 7
code "red check: refused" 1
has "red check named" "red: test"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"IN_PROGRESS","conclusion":""}]'
run check o/r 7
code "pending check: refused" 1
has "pending named" "pending: test"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"CANCELLED"},{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'
run check o/r 7
code "cancelled superseded by green: ready" 0

row() { printf '{"name":"%s","workflowName":"%s","status":"COMPLETED","conclusion":"%s","detailsUrl":"https://github.com/o/r/actions/runs/%s/job/9"}' "$1" "$2" "$3" "$4"; }

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-analyze' claude-review CANCELLED 100),$(row 'claude-review / second-analyze (b1, 13)' claude-review SUCCESS 200)]"
run check o/r 7
code "cancelled bare matrix job, newer run of the workflow: ready" 0
hasnt "superseded matrix row not red" "red:"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'claude-review / second-check' claude-review SKIPPED 200)]"
run check o/r 7
code "cancelled job, newer run skipped it: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 200),$(row 'other' claude-review SUCCESS 200)]"
run check o/r 7
code "cancelled row, no newer run of its workflow: refused" 1
has "cancelled without newer run red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'test' CI SUCCESS 200)]"
run check o/r 7
code "cancelled row, only another workflow is newer: refused" 1
has "other workflow newer stays red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'claude-review / first' claude-review FAILURE 200)]"
run check o/r 7
code "newer run of the workflow has a failure: refused" 1
has "newer run failure red" "red: claude-review / first (failure)"
hasnt "superseded row not named" "second-check"

reset
view '["REVIEWED"]' "[$(row lint '' CANCELLED 100),$(row other '' SUCCESS 200)]"
run check o/r 7
code "cancelled row with no workflow name: refused" 1
has "no workflow name stays red" "red: lint (cancelled)"

reset
view '["REVIEWED"]' '[{"name":"claude-review / second-check","workflowName":"claude-review","status":"COMPLETED","conclusion":"CANCELLED","detailsUrl":"https://github.com/o/r/runs/5"},{"name":"x","workflowName":"claude-review","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/actions/runs/200/job/9"}]'
run check o/r 7
code "cancelled row without a run id: refused" 1
has "no run id stays red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review CANCELLED 400),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "failure, cancelled, then newest success: ready" 0
hasnt "replaced failure not red" "red:"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "failure replaced by newer success: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review TIMED_OUT 300),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "timed out replaced by newer success: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review SUCCESS 300),$(row 'claude-review / review' review FAILURE 500)]"
run check o/r 7
code "success then newer failure: refused" 1
has "newer failure red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review SKIPPED 500)]"
run check o/r 7
code "failure then newer skipped: refused" 1
has "skipped never clears a failure" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review NEUTRAL 500)]"
run check o/r 7
code "failure then newer neutral: refused" 1
has "neutral never clears a failure" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/runs/5"},{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/actions/runs/200/job/9"}]'
run check o/r 7
code "failing row without a run id: refused" 1
has "failing row no run id red" "red: build (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/100/job/9"},{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/runs/5"}]'
run check o/r 7
code "passing row without a run id: refused" 1
has "passing row no run id red" "red: build (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","status":"COMPLETED","conclusion":"FAILURE"},{"name":"build","status":"COMPLETED","conclusion":"SUCCESS"}]'
run check o/r 7
code "status contexts without run ids: refused" 1
has "status context stays red" "red: build (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' other SUCCESS 500)]"
run check o/r 7
code "same name, other workflow: refused" 1
has "other workflow stays red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'unrelated' review SUCCESS 500)]"
run check o/r 7
code "failure with no other row of its name: refused" 1
has "lone failure red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' '[]'
run check o/r 7
code "no checks: refused" 1
has "no checks reason" "no checks"

for st in CLOSED MERGED; do
  reset
  view '["REVIEWED"]' "$GREEN" CLEAN feat-1-thing false "$st"
  run check o/r 7
  code "PR $st: refused" 1
  has "PR $st reason" "PR is $st"
done

reset
view '["REVIEWED"]' '[{"__typename":"StatusContext","context":"ci/legacy","state":"FAILURE"}]'
run check o/r 7
code "failing status context: refused" 1
has "failing status context named" "red: ci/legacy"

reset
view '["REVIEWED"]' '[{"__typename":"StatusContext","context":"ci/legacy","state":"PENDING"}]'
run check o/r 7
code "pending status context: refused" 1
has "pending status context named" "pending: ci/legacy"

reset
view '["needs-human"]'
run check o/r 7 --verdict "$tmp/no-such-verdict.md" --reviewer "$RID"
code "missing verdict file: refused" 1
has "missing verdict reason" "cannot read verdict file"
printf 'Looks fine.\nReview scope: full\nVERDICT: PASS\n' > "$tmp/nohead.md"
mkagent "$RID" reviewer "$tmp/nohead.md"
run check o/r 7 --verdict "$tmp/nohead.md" --reviewer "$RID"
code "verdict without Reviewed head: refused" 1
has "no head reason" "'Reviewed head' line is 'missing'"

reset
view '["REVIEWED"]' "$GREEN" CLEAN feat-1-thing true
run check o/r 7
code "draft: refused" 1

reset
view '["REVIEWED"]' "$GREEN" BLOCKED
run check o/r 7
code "BLOCKED merge state: refused" 1
has "blocked reason" "BLOCKED"
hasnt "blocked is not the unknown-state reason" "not computed"

export LAND_UNKNOWN_SLEEP=0 LAND_UNKNOWN_TRIES=4

reset
echo 2 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN: same decision as CLEAN" 0
last "UNKNOWN then CLEAN: ready on the settled read's head" "READY $SHA"
hasnt "UNKNOWN then CLEAN: nothing from the unknown read" "$OLD"
[ "$(cat "$FAKE_DIR/view.reads")" = 3 ] && ok "UNKNOWN then CLEAN: three reads" || bad "three reads" "$(cat "$FAKE_DIR/view.reads")"

reset
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
echo 1 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN, needs-human: needs review" 3

reset
files '[{"filename":"claude/hooks/x.sh"}]'
echo 1 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN, guard path: owner merge" 4

reset
echo 99 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN every read: refused" 1
has "UNKNOWN every read: says not computed" "GitHub has not computed the merge state yet"
has "UNKNOWN every read: says run again" "run the check again"
[ "$(cat "$FAKE_DIR/view.reads")" = 4 ] && ok "UNKNOWN every read: bounded by the tries" || bad "bounded" "$(cat "$FAKE_DIR/view.reads")"

reset
touch "$FAKE_DIR/hint"
run check o/r 7
code "hinted gh: check ready" 0
hasnt "hinted gh: check prints no hint" "hint:"
run after o/r 7
hasnt "hinted gh: after prints no hint" "hint:"

reset
touch "$FAKE_DIR/hint" "$FAKE_DIR/gh.fail"
run check o/r 7
code "failing gh: exit code unchanged" 2
has "failing gh: gh's own error shown" "gh: boom (HTTP 500)"

reset
files '[{"filename":"docs/a.md"},{"filename":".github/actions/setup/action.yml"}]'
run check o/r 7
code "one file off the allowlist: owner merge" 4
has "owner merge link" "OWNER-MERGE https://github.com/o/r/pull/7: owner merge"
has "workflow path named" "workflow path .github/actions/setup/action.yml"

reset
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/autonomy-gate.sh"}]'
run check o/r 7
code "renamed-from path off the allowlist: owner merge" 4

while read -r want p; do
  reset
  files "[{\"filename\":\"$p\"}]"
  run check o/r 7
  code "path table: $p" "$want"
done <<'TABLE'
4 merge-gate.py
4 merge_gate.sh
4 bin/merge-gate
4 bin/review-pass.sh
4 push_guard.py
4 hooks/pre-push
4 .hooks/x
4 settings.json
3 .github/workflows/x.yml
4 sandbox/x
4 pkg/claude/hooks/x
0 src/app.sh
0 scripts/cloudflare-purge.sh
0 docs.md
0 pkg/docs/x.md
0 .docs/x
0 .tests/x
0 .openspec/x
0 .claude/skills/x
0 .claude/agents/x.md
0 bin/team-dispatch
0 bin/team-mechanic
0 claude/commands/x.md
0 claude/hooks/team-chief-context.sh
0 claude/hooks/team-context-budget.sh
0 claude/hooks/compact-reinject.sh
4 claude/hooks/push-guard.py
4 claude/hooks/worktree-guard.sh
4 claude/hooks/block-secrets.sh
4 claude/hooks/deny-rules.sh
4 hooks/x.sh
0 src/hooks/useCart.ts
4 install.sh
4 install.ps1
4 scripts/overlay-lib.sh
4 scripts/install-manifest.sh
4 supabase/migrations/20261227_x.sql
4 db/migrate/001_drop.rb
4 bin/team-lib.sh
4 bin/team-security
4 home/gitconfig
4 home/bashrc.d/dotfiles.sh
0 src/home/Banner.tsx
4 infra/egress-allowlist.txt
4 infra/firewall.conf
4 claude/skills/land/SKILL.md
0 claude/skills/other/SKILL.md
0 claude/agents/eng.md
0 docs/x.md
0 changelog.d/feat-1.md
0 openspec/changes/x/proposal.md
0 tests/x_test.sh
0 CHANGELOG.md
0 README.md
0 TODO.md
0 PLAN.md
TABLE

for key in filename previous_filename; do
  reset
  echo '{"owner_only":["docs/secret/*/key.md"]}' > "$FAKE_DIR/policy-main.json"
  files "[{\"filename\":\"docs/ok.md\",\"$key\":\"docs/secret/a\\ndocs/b/key.md\"}]"
  run check o/r 7
  code "newline in $key: owner merge" 4
  has "newline in $key: reason" "a file name contains a newline"
done

reset
changed_files 5
run check o/r 7
code "listed files fewer than changedFiles: owner merge" 4
has "file count reason" "files listed"

reset
files "$(jq -n '[range(3000) | {filename: "docs/f\(.).md"}]')"
run check o/r 7
code "file list at the 3000 cap: owner merge" 4

reset
view '["REVIEWED"]' "$GREEN" CLEAN role-designer
run check o/r 7
code "mechanic role branch: owner merge" 4

reset
echo '{"land_allow":["src/**"],"owner_only":["src/Secret/**","**/vault.sh"],"owner_only_branches":["special-*"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"src/app.sh"}]'
run check o/r 7
code "land_allow from the base branch: ready" 0
grep -q 'review-policy.json?ref=main' "$FAKE_DIR/calls" && ok "policy read from base" || bad "policy read from base" "$(cat "$FAKE_DIR/calls")"
files '[{"filename":"src/secret/run.sh"}]'
run check o/r 7
code "owner_only beats land_allow" 4
files '[{"filename":"vault.sh"}]'
run check o/r 7
code "owner_only **/ glob matches a root file" 4
files '[{"filename":"src/app.sh"}]'
view '["REVIEWED"]' "$GREEN" CLEAN special-x
run check o/r 7
code "repo policy branch: owner merge" 4

reset
jq '.baseRefName = "release/v1+x#2"' "$FAKE_DIR/view.json" > "$FAKE_DIR/view.tmp" && mv "$FAKE_DIR/view.tmp" "$FAKE_DIR/view.json"
echo '{"owner_only":["docs/security/**"]}' > "$FAKE_DIR/policy-release%2Fv1%2Bx%232.json"
files '[{"filename":"docs/security/x.md"}]'
run check o/r 7
code "base branch with / + #: ref encoded, owner_only applies" 4

reset
echo '{"owner_only":["/docs/security/**"],"land_allow":["/src/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"docs/security/x.md"}]'
run check o/r 7
code "owner_only with a leading /: owner merge" 4
files '[{"filename":"src/app.sh"}]'
run check o/r 7
code "land_allow with a leading /: ready" 0

reset
echo '{"owner_only":["!docs/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "policy ! entry: owner merge" 4

for p in '{"land_allow":["!docs/**"]}' '{"owner_only_branches":["!main"]}' '{"human_floor":["!bin/pr-size"]}'; do
  reset
  echo "$p" > "$FAKE_DIR/policy-main.json"
  run check o/r 7
  code "policy ! entry $p: owner merge" 4
done

reset
echo '{"owner_only":[".docs/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"docs/x.md"}]'
run check o/r 7
code "owner_only dot stripped: .docs/** covers docs/x.md" 4

for api in files events graphql; do
  reset
  touch "$FAKE_DIR/$api.fail"
  run check o/r 7
  code "$api API failure: exit 2" 2
  hasnt "$api API failure: never READY" "READY"
done

reset
view '["REVIEWED","Needs-Human"]'
run check o/r 7
code "Needs-Human in any case with CI REVIEWED: needs review" 3

reset
view '["needs-human"]'
printf 'Looks fine.\nReview scope: full\nReviewed head: %s\n' "$SHA" > "$tmp/noverdict.md"
mkagent "$RID" reviewer "$tmp/noverdict.md"
run check o/r 7 --verdict "$tmp/noverdict.md" --reviewer "$RID"
code "verdict file with no VERDICT line: refused" 1
has "no VERDICT reason" "'missing', not VERDICT: PASS"

reset
files '[]'
run check o/r 7
code "no files listed (changedFiles 0): owner merge" 4

reset
view '["REVIEWED","needs-human"]'
run check nathan-iel-tran/do-no-work 7
code "needs-human with CI REVIEWED still needs a verdict" 3
verdict "$SHA" PASS
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
has "needs-human with CI REVIEWED: review-pass printed" "review-pass nathan-iel-tran/do-no-work 7 $SHA"
hasnt "needs-human with REVIEWED on: no label step" "--add-label"

reset
echo '{"human_floor":["src/**"]}' > "$FAKE_DIR/policy-feat-1-thing.json"
files '[{"filename":"src/app.js"}]'
run check o/r 7
code "human_floor only on the PR head is ignored: ready" 0

reset
echo '{"human_floor":["src/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"src/app.js"}]'
run check o/r 7
code "human_floor on the base: owner merge" 4

reset
echo 'not json' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "unreadable policy: refused" 1

reset
touch "$FAKE_DIR/policy.500"
run check o/r 7
code "policy server error: refused, not treated as missing" 1

reset
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"mergify[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
run check o/r 7
code "REVIEWED by another bot: needs review" 3

reset
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}},{"event":"unlabeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}},{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"me","type":"User"}}]' > "$FAKE_DIR/events.json"
run check o/r 7
code "CI label removed, then hand-added: needs review" 3

for ms in BEHIND HAS_HOOKS; do
  reset
  view '["REVIEWED"]' "$GREEN" "$ms"
  run check o/r 7
  code "merge state $ms: ready" 0
done

reset
touch "$FAKE_DIR/view.fail"
run check o/r 7
code "pr view failure: exit 2" 2

reset
echo '{"data":{"repository":{"mergeQueue":{"id":"MQ_1"}}}}' > "$FAKE_DIR/mq.json"
run check o/r 7
has "merge queue: no squash" "gh pr merge 7 -R o/r --match-head-commit $SHA"
hasnt "merge queue: squash absent" "--squash"

reset
view '["needs-human"]'
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"me","type":"User"}}]' > "$FAKE_DIR/events.json"
verdict "$SHA" PASS
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "dnw needs-human with verdict: ready" 0
has "dnw needs-human: review-pass" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/verdict.md $RID"
hasnt "hand REVIEWED does not count as CI" "NEEDS-REVIEW"

mkdir -p "$tmp/my dir"
cp "$tmp/verdict.md" "$tmp/my dir/v.md"
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/my dir/v.md" --reviewer "$RID"
has "verdict path with a space is quoted" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/my\\ dir/v.md $RID"

run check acme/do-no-work 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
hasnt "fork named do-no-work: no review-pass" "review-pass"

reset
run check o/r 7x
code "bad pr number: usage" 2
run check o/r 7 --verdict
code "verdict flag without file: usage" 2
run check o/r 7 --reviewer "$RID"
code "reviewer flag without a verdict: usage" 2

ann() { jq -n --argjson m "$2" '$m | map({annotation_level:"failure",message:.})' > "$FAKE_DIR/ann-$1.json"; }
routing_pr() {
  reset
  view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
}
routing_pr
ann 9 '["not auto-approved, labelled needs-human: t2","Process completed with exit code 1."]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing-only red with a full PASS on the head: ready" 0
last "routing-only red last line" "READY $SHA"
hasnt "routing-only red not named" "red:"
run check o/r 7
code "routing-only red with no verdict: refused" 1
has "routing-only red with no verdict stays red" "red: claude-review / review (failure)"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing-only red with a delta verdict: refused" 1
has "routing-only red with a delta verdict stays red" "red: claude-review / review (failure)"
verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing-only red with a verdict for another head: refused" 1
verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing-only red with a BLOCK: refused" 1
verdict "$SHA" PASS
mkagent "f1f2f3f4f5f6f7f8f" implementer "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer f1f2f3f4f5f6f7f8f
code "routing-only red with a non-reviewer id: refused" 1
has "routing-only red with a non-reviewer id stays red" "red: claude-review / review (failure)"
ann 9 '["not auto-approved, labelled needs-human: t2, review_config, human_floor, unseen, size"]'
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "every routing code: ready" 0
for m in 'not auto-approved, labelled needs-human: t2, important' 'not auto-approved, labelled needs-human: outside_diff' 'not auto-approved, labelled needs-human: error' 'claude-review failed: API error' 'not auto-approved, labelled needs-human: t2 and more'; do
  ann 9 "[$(jq -n --arg m "$m" '$m')]"
  run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
  code "annotation '$m': refused" 1
  has "annotation '$m' stays red" "red: claude-review / review (failure)"
done
ann 9 '["not auto-approved, labelled needs-human: t2","claude-review failed: API error"]'
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing plus another failure annotation: refused" 1
echo '[]' > "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "no failure annotation: refused" 1
rm "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "unreadable annotations: refused" 1

reset
view '["REVIEWED"]' "[$(row test CI FAILURE 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing-only red beside another red check: refused" 1
has "the other red check is named" "red: test (failure)"
hasnt "the routing check is not named" "claude-review"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing text on another check: refused" 1

reset
view '["REVIEWED"]' '[{"name":"claude-review / review","workflowName":"claude-review","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/300"}]'
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "routing red with no job id in its link: refused" 1

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2, important","Process completed with exit code 1."]'
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "t2, important: refused even with a PASS" 1
has "t2, important stays red" "red: claude-review / review (failure)"

reset
run after nathan-iel-tran/do-no-work 7
code "after: merged and applied" 0
has "after: merge sha" "MERGED aaaabbbbccccddddeeeeffff0000111122223333"
last "after: dnw-apply last line" "dnw-apply: dnw-doctor: 41 ok, 0 fail"

reset
run after Nathan-Iel-Tran/Do-No-Work 7
has "repo name matched without case" "dnw-apply: dnw-doctor"

reset
run after acme/do-no-work 7
code "after other repo" 0
grep -q dnw-apply "$FAKE_DIR/calls" && bad "after other repo: no dnw-apply" "$(cat "$FAKE_DIR/calls")" || ok "after other repo: no dnw-apply"

reset
echo 1 > "$FAKE_DIR/wait.code"
run after nathan-iel-tran/do-no-work 7
code "after dequeued: exit 1" 1
has "after dequeued: NOT-MERGED" "NOT-MERGED"
grep -q dnw-apply "$FAKE_DIR/calls" && bad "dequeued: no dnw-apply" "ran" || ok "dequeued: no dnw-apply"

reset
echo 2 > "$FAKE_DIR/wait.code"
run after o/r 7
code "after timeout: exit 2" 2
has "after timeout: WAIT-FAILED, not NOT-MERGED" "WAIT-FAILED"

reset
echo 1 > "$FAKE_DIR/apply.code"
run after nathan-iel-tran/do-no-work 7
code "dnw-apply failure: its exit status" 1
has "dnw-apply failure: last line shown" "dnw-apply: dnw-doctor: 41 ok, 0 fail"

LOCKNAMES='package-lock.json npm-shrinkwrap.json yarn.lock pnpm-lock.yaml bun.lock bun.lockb go.sum Cargo.lock uv.lock poetry.lock Pipfile.lock pdm.lock Gemfile.lock composer.lock packages.lock.json flake.lock mix.lock pubspec.lock'
LOCK_EXPECT=""
for n in $LOCKNAMES; do
  LOCK_EXPECT="$LOCK_EXPECT
build-config $n
build-config web/$n
build-config tests/fixtures/$n"
done
echo '{"land_allow":["src/**"],"owner_only":["src/vault/**","tests/e2e/secret_test.go"],"human_floor":["bin/pr-size","deploy/**"]}' > "$tmp/classes.json"
EXPECT_CLASSES='guard claude/hooks/push_guard_test.sh
guard .githooks/pre-push
guard bin/pr-size
guard deploy/run.sh
guard claude/skills/land/land.sh
guard .github/workflows/review.yml
guard pkg/claude/settings.json
guard .github/CODEOWNERS
guard src/push-guard.py
guard claude/rules.d/zz_test.md
allow claude/commands/deploy.test.md
test tests/x_test.sh
allow src/app.test.ts
allow pkg/__tests__/a.ts
sensitive tests/e2e/secret_test.go
allow internal/testdata/x.json
allow conftest.py
sensitive tests/auth/login_test.go
allow Src/Spec/a.rb
sensitive tests/.envrc
sensitive e2e/.env
sensitive test/fixtures/id_rsa
sensitive tests/certs/x.pem
sensitive test/x.service
sensitive .env.test.local
sensitive secrets.test.yaml
sensitive .envrc
sensitive src/lib/auth.ts
sensitive src/vault/x.go
sensitive ci/runner-compose.yml
sensitive .env
sensitive config/credentials.json
sensitive svc/launchd/x
sensitive com.x.plist
build-config pkg/e2e/package-lock.json
sensitive auth/package-lock.json
sensitive test/fixtures/id_ed25519
sensitive tests/id_ecdsa
sensitive tests/id_dsa
sensitive tests/fixtures/cert.pfx
sensitive e2e/release.jks
sensitive e2e/x.keystore
sensitive tests/x.p12
sensitive tests/.netrc
sensitive e2e/.npmrc
sensitive tests/.pypirc
sensitive tests/.pgpass
sensitive .netrc
allow .claude/skills/e2e/SKILL.md
allow .claude/skills/test/SKILL.md
allow .claude/skills/build/tests/run.sh
allow infra/terraform/envs/test/main.tf
allow k8s/overlays/e2e/deployment.yaml
allow drive/test/doctor.test.mjs
allow pkg/claude/skills/e2e/run_test.sh
build-config e2e/package.json
build-config e2e/Cargo.toml
build-config e2e/go.mod
build-config e2e/pyproject.toml
build-config e2e/Gemfile
allow test/config.yaml
allow test/notes.md
allow e2e/data.json
allow e2e/Makefile
build-config test/deno.lock
build-config test/Podfile.lock
build-config e2e/gradle.lockfile
build-config e2e/Package.resolved
test e2e/page.spec.ts
allow spec/models/user_spec.rb
allow test/helpers.go
allow e2e/run.sh
allow e2e/Package.swift
allow tests/build.rs
allow tests/noxfile.py
allow e2e/.pnpmfile.cjs
allow internal/test/helpers.go
allow .github/scripts/x_test.sh
allow spec/server/app.go
allow e2e/.hidden_test.go
allow pkg/x_TEST.go
allow web/A.Test.ts
allow pages/api/x.test.ts
allow web/pages/api/x.test.ts
sensitive tests/fixtures/key.p8
sensitive tests/fixtures/a.gpg
sensitive tests/fixtures/a.asc
sensitive tests/fixtures/a.ppk
sensitive tests/fixtures/kubeconfig
sensitive src/dev.kubeconfig.yaml
test internal/pkg/tests/x_test.go
test pkg/test/a_test.py
test pkg/tests/test_a.py
test pkg/__tests__/a_test.rs
test web/__tests__/a.test.tsx
test web/tests/a.test.js
test web/e2e/a.test.mjs
test web/spec/a.spec.js
test test/a_test.go
test __tests__/a.test.ts
test spec/a.spec.ts
test e2e/a.spec.js
allow pkg/tests/x_TEST.go
allow web/__tests__/A.Test.ts
allow pkg/tests/.hidden_test.go
allow pkg/tests/helper.go
allow pkg/tests/a_test.rb
guard app/migrations/test_0042_drop_users.py
guard alembic/versions/abc_test.py
allow app/management/commands/test_purge.py
allow dags/test_export.py
allow docker-entrypoint.d/40-seed_test.sh
allow app/routes/api.test.ts
allow src/test.d/a_test.go
allow pkg/tests/pages/x.test.ts.map
test pkg/spec/mock_test.sh
sensitive src/config/prod.env
sensitive .env-prod
sensitive src/env_local.yaml
sensitive .ssh/config
sensitive src/authorized_keys
sensitive src/known_hosts
sensitive infra/prod.tfvars
build-config infra/.terraform.lock.hcl
build-config tests/fixtures/.terraform.lock.hcl
build-config go.work.sum
allow bin/x_test.sh
allow bin/ci-wait
allow bin/sub/y.test.ts
workflow action.yml
workflow src/action.yaml
workflow tests/action.yml
workflow tools/x/ACTION.YML
guard claude/hooks/tests/yarn.lock
plain-workflow .github/workflows/ci.yml
plain-workflow .github/workflows/Build.YAML
workflow .github/workflows/sub/x.yml
workflow .github/actions/setup/action.yml
plain-workflow .github/workflows/integration_test.yml
plain-workflow .github/workflows/ci.test.yml
workflow .github/actions/test/action.yml
workflow .github/actions/e2e/action.yml
workflow .github/actions/build/package-lock.json
allow src/app.sh
allow src/my_test.d/app.go
allow docs/x.md
allow CHANGELOG.md
allow Makefile
guard hooks/pre-push'"$LOCK_EXPECT"
paths=$(printf '%s\n' "$EXPECT_CLASSES" | cut -d' ' -f2-)
reset
RC=0; OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/classes.json" $paths 2>&1)" || RC=$?
code "classify: exit" 0
[ "$OUT" = "$EXPECT_CLASSES" ] && ok "classify: every class" || bad "classify" "$(diff <(printf '%s\n' "$EXPECT_CLASSES") <(printf '%s\n' "$OUT"))"
[ ! -s "$FAKE_DIR/calls" ] && ok "classify makes no gh call" || bad "classify makes no gh call" "$(cat "$FAKE_DIR/calls")"
echo '{}' > "$tmp/emptypolicy.json"
floor_paths=$(jq -r '.human_floor[] | gsub("\\*+"; "x")' "$REPO/scripts/claude-review-lib/default-policy.json")
OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/emptypolicy.json" $floor_paths)"
[ -z "$(printf '%s\n' "$OUT" | grep -v '^guard ')" ] && ok "every default human_floor path is a guard path" || bad "default human_floor is guard" "$OUT"
run classify "$REPO/.github/review-policy.json" bin/x_test.sh bin/ci-wait
[ "$OUT" = "allow bin/x_test.sh
allow bin/ci-wait" ] && ok "this repo's policy: installed bin scripts are allowlisted, never tests" || bad "own policy bin" "$OUT"
echo '{"land_allow":"x"}' > "$tmp/badpolicy.json"
run classify "$tmp/badpolicy.json" a
code "classify: a bad policy shape is refused" 2
run classify "$tmp/none.json" a
code "classify: a missing policy file is refused" 2

for n in $LOCKNAMES; do
  reset
  files "[{\"filename\":\"svc/$n\"}]"
  run check o/r 7
  code "lockfile $n: ready" 0
  reset
  files "[{\"filename\":\"tests/fixtures/$n\"}]"
  run check o/r 7
  code "lockfile $n under a test directory: ready" 0
done
for p in '{"land_allow":null}' '{"land_allow":[1]}' '{"first_party_owners":"x"}' '{"human_floor":[null]}'; do
  reset
  files '[{"filename":"docs/a.md"}]'
  echo "$p" > "$FAKE_DIR/policy-main.json"
  run check o/r 7
  code "policy shape $p: refused" 1
done
for f in tests/.envrc e2e/.env test/fixtures/id_rsa tests/certs/x.pem test/x.service .env.test.local secrets.test.yaml; do
  reset
  files "[{\"filename\":\"$f\"}]"
  run check o/r 7
  code "sensitive $f beats the test class: owner merge" 4
done
reset
files '[{"filename":"action.yml"}]'
run check o/r 7
code "a root action.yml: owner merge" 4
files '[{"filename":"tools/x/action.yaml"}]'
run check o/r 7
code "a nested action.yaml: owner merge" 4
files '[{"filename":"bin/x_test.sh"}]'
echo '{"land_allow":["bin/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an installed bin script with a test name is not a test; land_allow lets it land" 0
echo '{}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an installed bin script with a test name and no land_allow: lands as bin/" 0
reset
files '[{"filename":".github/workflows/ci.yml"},{"filename":"docs/a.md"}]'
run check o/r 7
code "a plain workflow edit: CI REVIEWED is not trusted, needs a reviewer" 3
files '[{"filename":".github/actions/setup/action.yml"}]'
echo '{"land_allow":[".github/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a composite action edit with land_allow .github/**: owner merge" 4

reset
files '[{"filename":"claude/hooks/push_guard_test.sh"}]'
echo '{"land_allow":["claude/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a test inside a guard path: owner merge" 4
files '[{"filename":"bin/pr-size"}]'
echo '{"land_allow":["bin/**"],"human_floor":["bin/pr-size"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a human_floor path: owner merge" 4
files '[{"filename":"tests/test_deploy_auth.py"}]'
echo '{"owner_only":["tests/test_deploy_auth.py"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an owner_only test: owner merge" 4
files '[{"filename":"src/lib/auth.ts"}]'
echo '{"land_allow":["src/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "auth source: owner merge" 4
files '[{"filename":"lib/__tests__/app.test.ts"}]'
echo '{}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a named test file in a test directory outside the allowlist: ready" 0
files '[{"filename":"lib/app.test.ts"}]'
run check o/r 7
code "a test-named file outside any test directory: lands by default" 0
files '[{"filename":"lib/app.ts"}]'
run check o/r 7
code "the same source file without the test name: lands by default" 0
files '[{"filename":".github/workflows/unit_test.yml"}]'
run check o/r 7
code "a plain workflow with a test name: needs a reviewer" 3
files '[{"filename":".github/actions/test/action.yml"}]'
run check o/r 7
code "a local action under a test directory: owner merge" 4
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/x_test.sh"}]'
run check o/r 7
code "a test renamed out of a guard path: owner merge" 4

echo '{}' > "$tmp/nopolicy.json"
split() {
  local want=$1 label=$2
  shift 2
  RC=0; OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/nopolicy.json" "$@" 2>&1)" || RC=$?
  local bad_lines
  bad_lines=$(printf '%s\n' "$OUT" | grep -v "^$want " || true)
  [ -z "$bad_lines" ] && ok "split: $label is $want" || bad "split: $label" "want $want: $OUT"
}
pr_files() {
  local json="[" sep="" f
  for f in "$@"; do json="$json$sep{\"filename\":\"$f\"}"; sep=,; done
  reset
  files "$json]"
}
split plain-workflow "plain workflows" .github/workflows/ci.yml .github/workflows/deploy-sites.yml .github/workflows/evals.yml .github/workflows/actionlint.yml .github/workflows/test.yml .github/workflows/build.yaml .github/workflows/unit_test.yml
split build-config "build config" Cargo.toml Cargo.lock package.json package-lock.json go.mod go.sum pyproject.toml uv.lock crates/x/Cargo.toml web/package.json
split test "land-skill test files" tests/land_test.sh claude/skills/land/evals/owner-only-workflow-refused/case.yaml claude/skills/land/evals/files/bin/gh
split guard "hooks and deny rules" claude/hooks/autonomy-gate.sh claude/settings.example.json githooks/pre-push
split guard "push-guard" bin/push-guard.py claude/hooks/push_guard.py
split guard "merge-gate code" bin/pr-checks-gate.sh bin/review-pass claude/skills/land/land.sh claude/skills/land/SKILL.md
split guard "gate workflows" .github/workflows/auto-fix-gate.yml .github/workflows/golden-review-gate.yml .github/workflows/claude-review.yml .github/workflows/review.yml .github/workflows/fork-guard.yml .github/workflows/merge-queue.yml .github/workflows/pr-size-check.yml .github/workflows/auto-approve.yml .github/workflows/required-checks.yml .github/workflows/merge-queue-fork.yml
split sensitive "token handling" bin/team-app-token lib/team-app-token.sh .github/workflows/app-token.yml
split guard "the sandbox" sandbox/profile.sb bin/team-gate-sandbox
split workflow "local actions" .github/actions/setup/action.yml
split guard "land evals look-alikes outside the land skill" bin/skills/land/evals/x .claude/skills/land/evals/x drive/skills/land/evals/x.mjs .github/skills/land/evals/run.sh src/skills/land/evals/handler.go
split allow "bin scripts, including a lock-like name" bin/pr-lock.sh bin/ci-wait
split guard "dnw-apply and credential readers" bin/dnw-apply bin/callrec bin/team-security
split allow "drive scripts with a lock-like name" drive/src/file-lock.mjs
split guard "team credential code" bin/team-lib.sh
split guard "ruleset, review rollout and pin scripts" bin/repo-bootstrap bin/review-rollout bin/review-pin-bump
split allow "other bin scripts" bin/team-watch bin/pr-wait-merged bin/team-dispatch bin/team-mechanic claude/commands/x.md
split build-config "named lockfiles in an installed tree" drive/package-lock.json drive/yarn.lock

pr_files .github/workflows/actionlint.yml
run check o/r 7
code "the-factory #208 (actionlint.yml): bot REVIEWED alone needs a reviewer" 3
last "the-factory #208 last line" "NEEDS-REVIEW $SHA"
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "the-factory #208 with a full PASS on the head: ready" 0
last "the-factory #208 verdict last line" "READY $SHA"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer "$RID"
code "the-factory #208 with a delta verdict: refused" 1
pr_files Cargo.toml .github/workflows/ci.yml
run check o/r 7
code "build config beside a workflow: bot REVIEWED not trusted" 3
pr_files .github/workflows/auto-fix-gate.yml bin/pr-checks-gate.sh
run check o/r 7
code "the-factory #232 (auto-fix-gate.yml, pr-checks-gate.sh): owner merge" 4
has "the-factory #232 names the gate workflow" "guard path .github/workflows/auto-fix-gate.yml"
has "the-factory #232 names the gate script" "guard path bin/pr-checks-gate.sh"
pr_files .github/workflows/ci.yml .github/workflows/auto-fix-gate.yml
run check o/r 7
code "a plain workflow beside a gate workflow: owner merge" 4
hasnt "the plain workflow is not blamed" "path .github/workflows/ci.yml"
for n in 46 47; do
  pr_files Cargo.toml Cargo.lock
  run check o/r 7
  code "team-watch #$n (Cargo.toml): ready" 0
done
pr_files tests/land_test.sh claude/skills/land/evals/ci-reviewed-merge-queue/case.yaml
run check o/r 7
code "land-skill test files: ready" 0
pr_files tests/land_test.sh claude/skills/land/land.sh
run check o/r 7
code "land.sh with its test: owner merge" 4
pr_files bin/ci-wait
run check o/r 7
code "#188 (bin/ci-wait only): ready" 0
last "#188 last line" "READY $SHA"
pr_files bin/ci-wait bin/team-lib.sh
run check o/r 7
code "bin/ci-wait with bin/team-lib.sh: owner merge" 4
has "bin/team-lib.sh named" "guard path bin/team-lib.sh"
pr_files bin/team-dispatch
run check o/r 7
code "do-no-work #220 (bin/team-dispatch): bot REVIEWED lands" 0
verdict "$SHA" PASS
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "do-no-work #220 with a full PASS on the head: ready" 0
last "do-no-work #220 last line" "READY $SHA"
pr_files claude/hooks/team-chief-context.sh scripts/cloudflare-purge.sh
run check o/r 7
code "team context hook and an app script: ready" 0
for g in claude/hooks/push-guard.py claude/hooks/worktree-guard.sh claude/hooks/block-secrets.sh hooks/pre-push infra/egress-allowlist.txt; do
  pr_files "$g"
  run check o/r 7
  code "guard $g: owner merge" 4
  has "guard $g named" "guard path $g"
done
pr_files bin/team-app-token
run check o/r 7
code "token handling: owner merge" 4

ann() { jq -n --argjson m "$2" '$m | map({annotation_level:"failure",message:.})' > "$FAKE_DIR/ann-$1.json"; }
routing_pr() {
  reset
  view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
}
routing_pr
ann 9 '["not auto-approved, labelled needs-human: t2","Process completed with exit code 1."]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a full PASS on the head: ready" 0
last "routing-only red last line" "READY $SHA"
hasnt "routing-only red not named" "red:"
run check o/r 7
code "routing-only red with no verdict: refused" 1
has "routing-only red with no verdict stays red" "red: claude-review / review (failure)"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a delta verdict: refused" 1
has "routing-only red with a delta verdict stays red" "red: claude-review / review (failure)"
verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a verdict for another head: refused" 1
verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a BLOCK: refused" 1
verdict "$SHA" PASS
ann 9 '["not auto-approved, labelled needs-human: t2, review_config, human_floor, unseen, size"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "every routing code: ready" 0
for m in 'not auto-approved, labelled needs-human: t2, important' 'not auto-approved, labelled needs-human: outside_diff' 'not auto-approved, labelled needs-human: exec_log' 'not auto-approved, labelled needs-human: error' 'claude-review failed: API error' 'not auto-approved, labelled needs-human: t2 and more'; do
  ann 9 "[$(jq -n --arg m "$m" '$m')]"
  run check o/r 7 --verdict "$tmp/verdict.md"
  code "annotation '$m': refused" 1
  has "annotation '$m' stays red" "red: claude-review / review (failure)"
done
ann 9 '["not auto-approved, labelled needs-human: t2","claude-review failed: API error"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing plus another failure annotation: refused" 1
echo '[]' > "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "no failure annotation: refused" 1
rm "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "unreadable annotations: refused" 1
has "unreadable annotations stay red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row test CI FAILURE 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red beside another red check: refused" 1
has "the other red check is named" "red: test (failure)"
hasnt "the routing check is not named" "claude-review"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing text on another check: refused" 1

reset
view '["REVIEWED"]' '[{"name":"claude-review / review","workflowName":"claude-review","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/300"}]'
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing red with no job id in its link: refused" 1

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2, important","Process completed with exit code 1."]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "do-no-work #192 and #221 (t2, important): refused even with a PASS" 1
has "do-no-work #192 and #221 stay red" "red: claude-review / review (failure)"
reset
view '["REVIEWED"]' "$GREEN" CLEAN mechanic-fix-3
files '[{"filename":"Cargo.toml"}]'
run check o/r 7
code "a team-mechanic branch with plain files: owner merge" 4

OUT="$(tr -s '\n ' '  ' <"$REPO/claude/skills/land/SKILL.md")"
skill_says() { grep -qE -- "$2" <<<"$OUT" && ok "$1" || bad "$1" "SKILL.md lacks /$2/"; }
skill_says "skill: a round after a BLOCK is a re-review" 're-review is the next round after a BLOCK on an earlier head'
skill_says "skill: the re-review is spawned on Sonnet" 'Spawn it with .model: sonnet.'
skill_says "skill: the first and final full-diff reviews take no model, so they run on the card's Opus" 'first and the final full-diff reviews take no .model., so they run on the card.s Opus'
skill_says "skill: the re-review gets the last head, delta, full diff and earlier findings" 'last reviewed head.*delta since that head.*full diff file for context.*each earlier finding verbatim'
skill_says "skill: a re-review PASS clears its round only and is never the merge verdict" 're-review PASS clears that round only and is never passed to .land.sh check --verdict.'
skill_says "skill: the merge verdict is a fresh full-diff review of the final head without re-review inputs" 'fresh reviewer, with no .model. so it runs on the card.s Opus, for a full-diff review of the final head, with no Re-review inputs.*Only that verdict is the merge verdict'
skill_says "skill: a first review still gets a fresh reviewer" 'Spawn one fresh .reviewer. agent, never one that reviewed an earlier round'
skill_says "skill: the reviewer prompt asks for the three closing lines" 'three lines `Review scope: full`.*`Reviewed head: <full sha>`.*`VERDICT: PASS` or `VERDICT: BLOCK`'
skill_says "skill: the merge verdict is the builder's full PASS on the exact head with its reviewer id" "merge verdict is the builder's own final full-scope PASS on the exact head, with its reviewer agent ID"
skill_says "skill: a second reviewer only without such a PASS" 'Spawn a second fresh reviewer only when there is no such PASS, or it is for another head or scope'
skill_says "skill: the check takes --reviewer" 'land.sh check <owner/repo> <pr> --verdict <file> --reviewer <agent-id>'
skill_says "skill: a routing-only red is not red under a full PASS" 'routed the PR and found nothing.*important.*stays red'
skill_says "skill: land.sh refuses a verdict that is not a full review" 'land.sh. checks the head and the scope'
skill_says "skill: the report comes from land.sh report" 'land.sh report <agent-id>'

OUT="$(tr -s '\n ' '  ' <"$REPO/claude/skills/autobuild/SKILL.md")"
skill_says "autobuild: the merge verdict is the builder's full PASS with its reviewer agent ID" "merge verdict is the builder's own final full-scope Opus PASS on the exact final head, with its reviewer agent ID"
skill_says "autobuild: a fresh reviewer only without such a PASS" 'Only when there is no such PASS, or it is for another head or scope, spawn one fresh .reviewer. agent'
skill_says "autobuild: review-pass checks the reviewer card" 'checks the id is a .reviewer. card agent'
skill_says "autobuild: the implementer's reviewer report comes from land.sh report" 'land.sh report <agent-id>'

exit $fail
