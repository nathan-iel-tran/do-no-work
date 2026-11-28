#!/bin/bash
# PreToolUse: deny tool calls whose input contains a literal secret. Fails CLOSED:
# missing jq, unparseable input, or any unexpected exit produces a deny.
set -uo pipefail

finished=0
deny() {
  finished=1
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}
trap '[ "$finished" = 1 ] || deny "block-secrets hook failed unexpectedly (fail closed); fix or remove the hook"' EXIT

command -v jq >/dev/null 2>&1 || deny "block-secrets: jq not found, failing closed. Install jq."
input=$(cat) || deny "block-secrets: could not read stdin (fail closed)"
text=$(printf '%s' "$input" | jq -er 'if (.tool_input | type) != "object" then error("no tool_input") else . end | [.tool_input | .. | strings] | join("\n")' 2>/dev/null) \
  || deny "block-secrets: could not parse hook JSON or tool_input (fail closed)"

# name|ERE. Placeholders are filtered after matching (see below).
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
# A match containing any of these is a placeholder, not a credential.
placeholder='x{6,}|X{6,}|\.\.\.|EXAMPLE|example|placeholder|your[_-]|<[a-z_-]+>|0{10,}|\*{4,}'

# One grep over every pattern; the per-pattern loop below only runs when something matches.
all_re=""
for entry in "${patterns[@]}"; do all_re+="${all_re:+|}(${entry#*|})"; done
if ! printf '%s' "$text" | grep -qE -- "$all_re"; then finished=1; exit 0; fi

for entry in "${patterns[@]}"; do
  name=${entry%%|*}; re=${entry#*|}
  hits=$(printf '%s' "$text" | grep -oE -- "$re") ; rc=$?
  [ "$rc" -le 1 ] || deny "block-secrets: grep error (fail closed)"
  [ -n "$hits" ] || continue
  if printf '%s\n' "$hits" | grep -vqE -- "$placeholder"; then
    deny "Blocked: $name detected in tool input (value not shown). Use \$(pass personal/<name>) or an env var instead of a literal secret."
  fi
done
finished=1
exit 0
