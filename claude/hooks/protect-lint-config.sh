#!/bin/bash
set -uo pipefail

INPUT=$(cat)
grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
ask() {
  guard_log protect-lint-config "$2" ask "${FILE:-}" ""
  jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}'
  exit 0
}
FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty') || ask "protect-lint-config: could not parse the hook input, prompting." parse-failed
[ -n "$FILE" ] || exit 0
BASE=$(basename "$FILE")

edit_text() {
  printf '%s' "$INPUT" | jq -r '
    .tool_input
    | [.old_string, .new_string, .content, (.edits[]? | .old_string, .new_string)]
    | map(select(. != null)) | join("\n")'
}

is_plain_config() {
  case "$BASE" in
    .eslintrc*|eslint.config.*|.golangci.*|ruff.toml|.ruff.toml) return 0 ;;
    .prettierrc*|biome.json|.markdownlint*|.pre-commit-config.yaml) return 0 ;;
    aiq-lint-baseline.json|*baseline*.json) return 0 ;;
  esac
  return 1
}

matches_or_errors() {
  local text
  text=$(edit_text) || return 0
  printf '%s' "$text" | grep_drain -q "$@"
  [ "$?" -ne 1 ]
}

touches_tool_sections() {
  matches_or_errors -E '\[tool\.(ruff|mypy|pyright)'
}

touches_strict_keys() {
  matches_or_errors -iE 'strict|noImplicit|noUnchecked|exactOptional|useUnknown|noFallthrough'
}

needs_ask() {
  is_plain_config && return 0
  case "$BASE" in
    pyproject.toml) touches_tool_sections ;;
    tsconfig*.json) touches_strict_keys ;;
    *) return 1 ;;
  esac
}

needs_ask || exit 0
guard_log protect-lint-config lint-config ask "$FILE" "$(printf '%s' "$INPUT" | jq -r '.cwd // empty')"
jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:"lint/type config change: fix the code instead, or confirm"}}'
