#!/bin/bash
# permissionDecision deny blocks the tool call: https://code.claude.com/docs/en/hooks

LIB="$HOME/.local/bin/team-lib.sh"
WRITE_TOOLS="Edit Write MultiEdit NotebookEdit"
READ_TOOLS="Read Glob Grep"
GUARDED_TOOLS="$WRITE_TOOLS $READ_TOOLS Bash"
finished=0
input=""

guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }

deny() {
  finished=1
  guard_log team-mechanic-write-guard "$2" deny "$input" "$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)"
  jq -nc --arg r "team-mechanic-write-guard: $1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}' ||
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"team-mechanic-write-guard failed"}}\n'
  exit 0
}

trap '[ "$finished" = 1 ] || deny "the guard failed unexpectedly, so the call is blocked" hook-failed' EXIT

is_mechanic() {
  local agent
  [ "${DNW_TEAM_ROLE:-}" != mechanic ] || return 0
  agent="$(jq -r 'if type == "object" then (.agent_type // "") else "" end' <<<"$input" 2>/dev/null)" || {
    echo "team-mechanic-write-guard: hook input is not JSON" >&2
    return 1
  }
  [ "$agent" = mechanic ]
}

target_path() {
  jq -er 'if (.tool_input | type) == "object" then (.tool_input.file_path // .tool_input.notebook_path // .tool_input.path // .cwd // "") else error("no tool_input") end' <<<"$input"
}

check_path() {
  local path reason fn="$1"
  path="$(target_path 2>/dev/null)" || deny "the tool call has no readable path" path-missing
  reason="$($fn "$path" 2>&1)" || deny "${reason:-$path is not allowed}" outside-scope
}

check_glob() {
  local pattern reason
  pattern="$(jq -r 'if .tool_name == "Glob" then .tool_input.pattern elif .tool_name == "Grep" then .tool_input.glob else null end | strings' <<<"$input" 2>/dev/null)" || deny "the glob is unreadable" glob-unreadable
  case "$pattern" in
    *..*) deny "a glob may not contain .." glob-escape ;;
    /* | ~*)
      reason="$(team_mechanic_read_ok "${pattern%%[*?[{]*}" 2>&1)" || deny "${reason:-the glob leaves the worktree}" glob-escape
      ;;
  esac
}

check_bash() {
  local command reason
  command="$(jq -er '.tool_input.command' <<<"$input" 2>/dev/null)" || deny "the Bash call has no command" command-missing
  reason="$(team_mechanic_bash_ok "$command" 2>&1)" || deny "${reason:-the command is not allowed}" bash-denied
}

main() {
  local tool
  input="$(cat)" || deny "cannot read the hook input" stdin-failed
  is_mechanic || {
    finished=1
    exit 0
  }
  tool="$(jq -er '.tool_name' <<<"$input" 2>/dev/null)" || deny "the hook input has no tool_name" parse-failed
  case " $GUARDED_TOOLS " in *" $tool "*) ;; *)
    finished=1
    exit 0
    ;;
  esac
  [ -r "$LIB" ] || deny "team-lib.sh not found at $LIB, so the scope cannot be read" lib-missing
  # shellcheck source=bin/team-lib.sh
  . "$LIB"
  case " $WRITE_TOOLS " in *" $tool "*) check_path team_mechanic_write_ok ;; esac
  case " $READ_TOOLS " in *" $tool "*)
    check_path team_mechanic_read_ok
    check_glob
    ;;
  esac
  [ "$tool" != Bash ] || check_bash
  finished=1
  exit 0
}

main
