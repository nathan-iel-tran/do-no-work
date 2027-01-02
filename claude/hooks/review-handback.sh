#!/bin/bash
# PreToolUse hook on SubagentHandback, declared in the reviewer card frontmatter.
# Refuses a malformed reviewer report up to twice per run (exit 2, the reason on stderr); the third goes through.
# Any failure of its own lets the report through: review-save is the strict step.
set -uo pipefail

INPUT=$(cat)
pass() { exit 0; }

field() { printf '%s' "$INPUT" | jq -r "$1 // empty" 2>/dev/null; }

[ "$(field .tool_name)" = SubagentHandback ] || pass
[ "$(field .agent_type)" = reviewer ] || pass
AGENT=$(field .agent_id)
[[ "$AGENT" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || pass
MESSAGE=$(field .tool_input.message)
[ -n "$MESSAGE" ] || pass

CHECKER=${REVIEW_SAVE_BIN:-$(command -v review-save 2>/dev/null || true)}
[ -n "$CHECKER" ] || CHECKER=$HOME/.local/bin/review-save
[ -n "$CHECKER" ] && [ -r "$CHECKER" ] || pass

prompt_has_sha() {
  local tp dir f
  tp=$(field .transcript_path)
  [ -n "$tp" ] || return 0
  dir=$(dirname "$tp")
  f=$(find "$dir" -type f -name "agent-$AGENT.jsonl" -path '*/subagents/*' 2>/dev/null | head -n 1)
  [ -n "$f" ] || return 0
  head -n 1 "$f" | grep -qE '[0-9a-f]{40}'
}

mode=()
prompt_has_sha || mode=(--no-head)

reason=$(printf '%s' "$MESSAGE" | bash "$CHECKER" --check-report "${mode[@]+"${mode[@]}"}" 2>/dev/null)
[ "$?" -eq 1 ] || pass

STATE=${REVIEW_HANDBACK_STATE:-${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/dnw-review-handback-$(id -u)}
mkdir -p "$STATE" 2>/dev/null || pass
count=0
[ ! -r "$STATE/$AGENT" ] || count=$(cat "$STATE/$AGENT" 2>/dev/null || echo 0)
[[ "$count" =~ ^[0-9]+$ ]] || count=0
[ "$count" -lt 2 ] || pass
printf '%s' "$((count + 1))" >"$STATE/$AGENT" 2>/dev/null || pass
echo "review format: $reason" >&2
exit 2
