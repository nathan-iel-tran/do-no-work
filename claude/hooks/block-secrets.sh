#!/bin/bash
set -uo pipefail

finished=0
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
input=""
cwd_of() { printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null; }
deny() {
  finished=1
  guard_log block-secrets "$2" deny "$input" "$(cwd_of)"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}
trap '[ "$finished" = 1 ] || deny "block-secrets hook failed unexpectedly (fail closed); fix or remove the hook" hook-failed' EXIT

command -v jq >/dev/null 2>&1 || deny "block-secrets: jq not found, failing closed. Install jq." jq-missing
input=$(cat) || deny "block-secrets: could not read stdin (fail closed)" stdin-failed
text=$(printf '%s' "$input" | jq -er 'if (.tool_input | type) != "object" then error("no tool_input") else . end | [.tool_input | .. | strings] | join("\n")' 2>/dev/null) \
  || deny "block-secrets: could not parse hook JSON or tool_input (fail closed)" parse-failed

grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }

patterns=(
  'AWS access key|\b(AKIA|ASIA)[0-9A-Z]{16}\b'
  'GitHub token|\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,}'
  'Anthropic API key|sk-ant-[A-Za-z0-9_-]{20,}'
  'OpenAI API key|\bsk-(proj-|svcacct-)?[A-Za-z0-9_-]{32,}'
  'Slack token|xox[bpars]-[A-Za-z0-9-]{10,}'
  'Stripe live key|\b(sk|rk)_live_[A-Za-z0-9]{20,}'
  'Google API key|\bAIza[0-9A-Za-z_-]{35}\b'
  'Private key block|-----BEGIN [A-Z ]*PRIVATE KEY-----'  # public-safety: allow (pattern, not a key)
  'Authorization header token|[Aa]uthorization["'"'"']?[:=][[:space:]]*["'"'"']?(Bearer|Token|Bot)[[:space:]]+[A-Za-z0-9._~+/=-]{20,}'
  'JWT|\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{5,}'
)
placeholder='x{6,}|X{6,}|\.\.\.|EXAMPLE|example|placeholder|your[_-]|<[a-z_-]+>|0{10,}|\*{4,}'

all_re=""
for entry in "${patterns[@]}"; do all_re+="${all_re:+|}(${entry#*|})"; done
printf '%s' "$text" | grep_drain -qE -- "$all_re"; rc=$?
[ "$rc" -le 1 ] || deny "block-secrets: grep error (fail closed)" grep-failed
if [ "$rc" -eq 1 ]; then finished=1; exit 0; fi

for entry in "${patterns[@]}"; do
  name=${entry%%|*}; re=${entry#*|}
  hits=$(printf '%s' "$text" | grep -oE -- "$re") ; rc=$?
  [ "$rc" -le 1 ] || deny "block-secrets: grep error (fail closed)" grep-failed
  [ -n "$hits" ] || continue
  printf '%s\n' "$hits" | grep_drain -vqE -- "$placeholder"; rc=$?
  [ "$rc" -le 1 ] || deny "block-secrets: grep error (fail closed)" grep-failed
  if [ "$rc" -eq 0 ]; then
    deny "Blocked: $name detected in tool input (value not shown). Use \$(pass personal/<name>) or an env var instead of a literal secret." secret-detected
  fi
done
finished=1
exit 0
