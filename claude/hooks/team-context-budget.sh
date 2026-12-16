#!/bin/bash
# The transcript is written asynchronously, so its last line can be half-written: https://code.claude.com/docs/en/hooks

LIB="$HOME/.local/bin/team-lib.sh"
TAIL_LINES=50
MARKER_REL=".claude/team/budget-warned"

warn() { echo "team-context-budget: $*" >&2; }

input_field() {
  jq -r --arg f "$1" 'if type == "object" then (.[$f] // "") else "" end' <<<"$2"
}

worktree_root() {
  local out
  if ! out="$(git -C "$1" rev-parse --show-toplevel 2>&1)"; then
    warn "cannot find the git worktree for $1: $out"
    return 1
  fi
  printf '%s\n' "$out"
}

load_config() {
  local err
  err="$(mktemp)" || {
    warn "cannot create a scratch file"
    return 1
  }
  if [ ! -r "$LIB" ]; then
    rm -f "$err"
    warn "team-lib.sh not found at $LIB"
    return 1
  fi
  # shellcheck source=bin/team-lib.sh
  . "$LIB"
  if ! team_config_load 2>"$err"; then
    warn "config unusable: $(head -n 1 "$err")"
    rm -f "$err"
    return 1
  fi
  rm -f "$err"
}

last_total() {
  tail -n "$TAIL_LINES" "$1" | jq -Rc '
    fromjson?
    | select(.type == "assistant" and ((.isSidechain // false) | not) and ((.message.usage // null) | type) == "object")
    | .message.usage
    | (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)
  ' | tail -n 1
}

at_budget() {
  jq -ne --argjson t "$1" --argjson r "$2" --argjson w "$3" \
    '$t >= ((($r * $w * 1000000 | round) / 1000000) | ceil)' >/dev/null
}

handoff_message() {
  local total="$1" window="$2" pct=$(($1 * 100 / $2))
  printf 'Context budget reached: %s of %s tokens (%s%%). Hand off now. Commit your work in progress, write .claude/HANDOFF.md (first line "commit: <sha>", then done, next, open questions), write .claude/team/result.json as {"status":"handoff"}, then stop. Do not compact and do not start anything new.' \
    "$total" "$window" "$pct"
}

mark_warned() {
  local marker="$1/$MARKER_REL" err
  if ! err="$({ mkdir -p "$1/.claude/team" && printf '%s\n' "$2" >"$marker"; } 2>&1)"; then
    warn "cannot write the budget marker $marker: $err"
  fi
}

already_warned() {
  [ -r "$1/$MARKER_REL" ] && [ "$(cat "$1/$MARKER_REL")" = "$2" ]
}

check_budget() {
  local input="$1" transcript cwd root total ratio window out rc=0
  if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$input"; then
    warn "hook input is not JSON"
    return 0
  fi
  transcript="$(input_field transcript_path "$input")"
  cwd="$(input_field cwd "$input")"
  if [ -z "$transcript" ]; then
    warn "hook input has no transcript_path"
    return 0
  fi
  root="$(worktree_root "${cwd:-$PWD}")" || return 0
  already_warned "$root" "$transcript" && return 0
  load_config || return 0
  if [ ! -r "$transcript" ]; then
    warn "transcript not readable: $transcript"
    return 0
  fi
  total="$(last_total "$transcript")"
  if [ -z "$total" ]; then
    warn "no assistant usage found in the last $TAIL_LINES transcript lines of $transcript"
    return 0
  fi
  ratio="$(team_cfg .handoff_ratio)" || return 0
  window="$(team_cfg .context_window_tokens)" || return 0
  at_budget "$total" "$ratio" "$window" || rc=$?
  [ "$rc" -eq 0 ] || {
    [ "$rc" -eq 1 ] || warn "budget comparison failed (jq exit $rc)"
    return 0
  }
  out="$(jq -nc --arg ctx "$(handoff_message "$total" "$window")" \
    '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$ctx}}')" || {
    warn "cannot emit the handoff instruction"
    return 0
  }
  mark_warned "$root" "$transcript"
  printf '%s\n' "$out"
}

main() {
  local input
  [ "${DNW_TEAM_ROLE:-}" = eng ] || return 0
  input="$(cat)"
  check_budget "$input"
}

main
exit 0
