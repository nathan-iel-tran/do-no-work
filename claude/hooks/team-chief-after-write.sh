#!/bin/bash
# PostToolUse exit code 2 shows stderr to Claude: https://code.claude.com/docs/en/hooks

LIB="$HOME/.local/bin/team-lib.sh"
FILE_TOOLS="Edit Write MultiEdit NotebookEdit"

fail() {
  echo "team-chief-after-write: $*" >&2
  exit 2
}

is_chief() {
  local agent
  [ "${DNW_TEAM_ROLE:-}" != chief ] || return 0
  agent="$(jq -r 'if type == "object" then (.agent_type // "") else "" end' <<<"$1" 2>/dev/null)" || return 1
  [ "$agent" = chief ]
}

main() {
  local input tool path canon out rc=0
  input="$(cat)" || fail "cannot read the hook input"
  is_chief "$input" || exit 0
  tool="$(jq -er '.tool_name' <<<"$input" 2>/dev/null)" || fail "the hook input has no tool_name"
  case " $FILE_TOOLS " in *" $tool "*) ;; *) exit 0 ;; esac
  [ -r "$LIB" ] || fail "team-lib.sh not found at $LIB"
  # shellcheck source=bin/team-lib.sh
  . "$LIB"
  team_config_load 2>/dev/null || fail "the team config does not load: $(team_config_load 2>&1 >/dev/null | head -n 1)"
  [ -n "$(team_cfg .knowledge.after_write)" ] || exit 0
  path="$(jq -er '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input" 2>/dev/null)" || fail "the tool call has no path"
  team_knowledge_is_scratch "$path" && exit 0
  out="$(team_knowledge_write_ok "$path" 2>&1)" || fail "$path is outside knowledge.write_paths, so after_write did not run: $out"
  canon="$(team_knowledge_canon "$path")" || fail "cannot resolve $path"
  out="$(team_knowledge_after_write "$canon")" || rc=$?
  [ "$rc" -eq 0 ] || fail "after_write failed (exit $rc) for $canon: $(printf '%s' "$out" | tail -n 10)"
  jq -nc --arg c "$canon" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:("after_write ran for " + $c + " and succeeded")}}'
}

main
