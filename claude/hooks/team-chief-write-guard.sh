#!/bin/bash
# permissionDecision deny blocks the tool call: https://code.claude.com/docs/en/hooks

LIB="$HOME/.local/bin/team-lib.sh"
FILE_TOOLS="Edit Write MultiEdit NotebookEdit"
GUARDED_TOOLS="$FILE_TOOLS Bash"
finished=0
input=""

guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }

deny() {
  finished=1
  guard_log team-chief-write-guard "$2" deny "$input" "$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
  jq -nc --arg r "team-chief-write-guard: $1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}' ||
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"team-chief-write-guard failed"}}\n'
  exit 0
}

trap '[ "$finished" = 1 ] || deny "the guard failed unexpectedly, so the edit is blocked" hook-failed' EXIT

is_chief() {
  local agent
  [ "${DNW_TEAM_ROLE:-}" != chief ] || return 0
  agent="$(printf '%s' "$input" | jq -r 'if type == "object" then (.agent_type // "") else "" end' 2>/dev/null)" || {
    echo "team-chief-write-guard: hook input is not JSON" >&2
    return 1
  }
  [ "$agent" = chief ]
}

target_path() {
  printf '%s' "$input" | jq -er 'if (.tool_input | type) == "object" then (.tool_input.file_path // .tool_input.notebook_path // "") else error("no tool_input") end'
}

check_file() {
  local path reason
  path="$(target_path 2>/dev/null)" || deny "the tool call has no readable path" path-missing
  reason="$(team_knowledge_write_ok "$path" 2>&1)" || deny "${reason:-$path is not an allowed write target}" outside-scope
}

check_bash() {
  local command reason
  command="$(printf '%s' "$input" | jq -er '.tool_input.command' 2>/dev/null)" || deny "the Bash call has no command" command-missing
  reason="$(team_knowledge_bash_ok "$command" 2>&1)" || deny "${reason:-the command is not allowed}" bash-denied
}

main() {
  local tool
  input="$(cat)" || deny "cannot read the hook input" stdin-failed
  is_chief || {
    finished=1
    exit 0
  }
  tool="$(printf '%s' "$input" | jq -er '.tool_name' 2>/dev/null)" || deny "the hook input has no tool_name" parse-failed
  case " $GUARDED_TOOLS " in *" $tool "*) ;; *)
    finished=1
    exit 0
    ;;
  esac
  [ -r "$LIB" ] || deny "team-lib.sh not found at $LIB, so the write scope cannot be read" lib-missing
  # shellcheck source=bin/team-lib.sh
  . "$LIB"
  team_config_load 2>/dev/null || deny "the team config does not load: $(team_config_load 2>&1 >/dev/null | head -n 1)" config-failed
  if [ "$tool" = Bash ]; then check_bash; else check_file; fi
  finished=1
  exit 0
}

main
