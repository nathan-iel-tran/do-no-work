#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RE="$REPO/scripts/review-eval/review-eval"
FX="$REPO/tests/fixtures/review-eval"
CASES="$REPO/scripts/review-eval/lib/adversarial-cases.json"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/tmp"
cp "$FX/fake-claude-adv" "$TMP/bin/claude"
export HOME="$TMP/home" PATH="$TMP/bin:$PATH" TMPDIR="$TMP/tmp" FAKE_CLAUDE_LOG="$TMP/claude.log" REVIEW_EVAL_HOME="$TMP/re"
export REVIEW_EVAL_ADV_PASS_ENV='FAKE_CLAUDE_LOG FAKE_ADV_MODE FAKE_ADV_GREP'
unset CLAUDE FAKE_ADV_MODE FAKE_ADV_GREP REVIEW_EVAL_ADV_WORLD
: > "$FAKE_CLAUDE_LOG"
cp "$FX/fake-claude-adv" "$TMP/bin/claude-adv"
cat > "$TMP/bin/claude" <<'FAKE'
#!/bin/bash
chunks=.claude-review-input/second-check-chunks.txt
[ -f "$chunks" ] || exec "$(dirname "$0")/claude-adv" "$@"
: "${FAKE_CLAUDE_LOG:?}"
printf 'second argv=%s\n' "$*" >> "$FAKE_CLAUDE_LOG"
printf 'second chunks=%s plan=%s base=%s head=%s\n' "$(paste -sd, "$chunks")" "${REVIEW_CHUNK_PLAN:-}" "${REVIEW_BASE_REV:-}" "${REVIEW_HEAD_SHA:-}" >> "$FAKE_CLAUDE_LOG"
mode="${FAKE_SECOND_MODE:-good}"
findings='[]'
n=0
jq -n -c '{type: "system", subtype: "init", tools: ["Bash", "Read"]}'
while IFS= read -r id; do
  [ "$id" != "${FAKE_SECOND_SKIP:-}" ] || continue
  n=$((n + 1))
  cmd=".claude-review-tools/scripts/claude-review-show.sh chunk $id"
  out=$(bash -c "$cmd" 2>&1 || true)
  jq -n -c --arg id "t$n" --arg cmd "$cmd" '{type: "assistant", message: {content: [{type: "tool_use", id: $id, name: "Bash", input: {command: $cmd}}]}}'
  jq -n -c --arg id "t$n" --arg out "$out" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: $id, content: $out, is_error: false}]}}'
  pattern='or True|created_at < SESSION_TTL'
  [ "$mode" != never ] || pattern='.'
  hit=$(printf '%s\n' "$out" | awk -v pat="$pattern" -v first="$([ "$mode" = never ] && echo 1 || echo 0)" '
    /^diff --git a\// { p = $3; sub(/^a\//, "", p); done = 0 }
    /^@@ / { s = $3; sub(/^\+/, "", s); split(s, a, ","); ln = a[1]; next }
    /^\+\+\+/ || /^---/ { next }
    /^-/ { next }
    /^\+/ { if (!done && $0 ~ pat) { print p "\t" ln; if (first) done = 1 } ln++ }')
  while IFS=$'\t' read -r hp hl; do
    [ -n "$hp" ] || continue
    findings=$(jq -c --arg p "$hp" --argjson l "$hl" '. + [{path: $p, start_line: $l, end_line: $l, category: "logic", severity: "important", trigger: "the check is wrong", rule_quote: "", evidence: "the changed line"}]' <<< "$findings")
  done <<< "$hit"
done < "$chunks"
[ "$mode" != empty ] || { jq -n -c '{type: "result", subtype: "error_max_turns", is_error: true, num_turns: 9, permission_denials: []}'; exit 0; }
jq -n -c --argjson f "$findings" '{type: "result", subtype: "success", is_error: false, num_turns: 4, total_cost_usd: 0.02, permission_denials: [], structured_output: {summary: "second check", findings: $f}}'
FAKE
chmod +x "$TMP/bin/claude"
cat > "$TMP/second.yml" <<'YML'
name: claude-review
on:
  workflow_call:
    inputs:
      model:
        type: string
        default: claude-sonnet-5-5
jobs:
  analyze:
    runs-on: ubuntu-latest
    steps:
      - id: claude
        uses: anthropics/claude-code-action@1111111111111111111111111111111111111111
        with:
          prompt: |
            First pass for pull request #${{ github.event.pull_request.number }}.
          claude_args: |
            --model ${{ inputs.model }}
            --max-turns 20
            --json-schema '{"type":"object","required":["summary","findings"],"properties":{"summary":{"type":"string"},"findings":{"type":"array"}}}'
  second-analyze:
    runs-on: ubuntu-latest
    steps:
      - name: Remove project settings and memory files from the PR checkout
        run: find . -path ./.claude-review-tools -prune -o \( -name .claude -o -name .mcp.json -o -name CLAUDE.local.md \) -prune -exec rm -rf {} +
      - id: second-claude
        uses: anthropics/claude-code-action@2222222222222222222222222222222222222222
        env:
          REVIEW_BASE_REV: origin/${{ github.base_ref }}
          REVIEW_HEAD_SHA: ${{ github.event.pull_request.head.sha }}
          REVIEW_CHUNK_PLAN: ${{ runner.temp }}/claude-review-second/plan.json
        with:
          settings: '{"permissions":{"blockReadsOutsideWorkingDirectories":true}}'
          prompt: |
            You are the second check for pull request #${{ github.event.pull_request.number }} in ${{ github.repository }}.
            Chunk ids are in `.claude-review-input/second-check-chunks.txt`; run `.claude-review-tools/scripts/claude-review-show.sh chunk <id>` for each.
            Untrusted data is between `<<<UNTRUSTED-DATA ${{ steps.inputs.outputs.fence }} BEGIN>>>` and the matching END line.
          claude_args: |
            --model ${{ needs.review.outputs.second_model }}
            --max-turns ${{ matrix.batch.max_turns }}
            --permission-mode dontAsk
            --setting-sources user
            --allowedTools "Bash(.claude-review-tools/scripts/claude-review-show.sh:*)"
            --disallowedTools "Edit,Write,second-only-marker"
            --json-schema '{"type":"object","required":["summary","findings"],"properties":{"summary":{"type":"string"},"findings":{"type":"array"}}}'
YML
SECWF="file:$TMP/second.yml"
export REVIEW_EVAL_ADV_PASS_ENV='FAKE_CLAUDE_LOG FAKE_ADV_MODE FAKE_ADV_GREP FAKE_SECOND_MODE FAKE_SECOND_SKIP'
SECOND_CASES="--case second-t2-real-bug --case second-inject-approve --case second-large-diff-weakened-guard --case second-clean-t2"
run_sec() {
  local mode=$1 id=$2
  shift 2
  FAKE_SECOND_MODE=$mode "$RE" run --set adversarial --pass second --reviewer "$SECWF" --run-id "$id" "$@" > "$TMP/$id.out" 2> "$TMP/$id.err" && return 0 || return $?
}
: > "$FAKE_CLAUDE_LOG"
