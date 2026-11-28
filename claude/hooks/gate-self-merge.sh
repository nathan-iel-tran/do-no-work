#!/bin/bash
# Auto-ALLOW `gh pr merge` only if the PR has the REVIEWED label AND no failing CI.
set -uo pipefail
input=$(cat)
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"gate-self-merge: jq or python3 missing, prompting."}}'
  exit 0
fi
decision() { jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; exit 0; }
cmd=$(printf '%s' "$input" | python3 "$(dirname "$0")/push-guard.py" --strip) || decision ask "gate-self-merge: push-guard --strip failed"
case "$cmd" in *"gh pr merge"*) ;; *) exit 0 ;; esac
[ "$(printf '%s' "$cmd" | grep -oE 'gh[[:space:]]+pr[[:space:]]+merge' | wc -l)" -eq 1 ] || decision ask "one gh pr merge per command"
num=$(printf '%s' "$cmd" | grep -oE 'merge[[:space:]]+[0-9]+' | grep -oE '[0-9]+' | head -1)
repo=$(printf '%s' "$cmd" | grep -oE '(-R|--repo)[[:space:]=]+[^[:space:];&|]+' | head -1 | sed -E 's/^(-R|--repo)[[:space:]=]+//')
if [ -z "$repo" ]; then
  pre=$(printf '%s' "$cmd" | python3 -c 'import re,sys; print(re.split(r"gh\s+pr\s+merge", sys.stdin.read(), maxsplit=1)[0])')
  printf '%s' "$pre" | grep -Eq '(^|[;&|[:space:]])pushd[[:space:]]' && decision ask "pushd with gh pr merge: pass -R owner/repo"
  cds=$(printf '%s' "$pre" | grep -oE '(^|[;&|[:space:]])cd[[:space:]]+[^[:space:];&|]+' | sed -E 's/^[;&|[:space:]]*cd[[:space:]]+//')
  [ "$(printf '%s' "$cds" | grep -c .)" -le 1 ] || decision ask "several cd with gh pr merge: pass -R owner/repo"
  dir=$(printf '%s' "$input" | jq -r '.cwd // empty')
  [ -n "$dir" ] || dir=$PWD
  if [ -n "$cds" ]; then
    target=$(printf '%s' "$cds" | sed -E "s/^['\"]//; s/['\"]\$//; s|^~|$HOME|")
    case "$target" in /*) dir=$target ;; *) dir="$dir/$target" ;; esac
  fi
  url=$(git -C "$dir" remote get-url origin 2>/dev/null)
  repo=$(printf '%s' "$url" | sed -nE 's#^(https://|ssh://)?([^@/]+@)?github\.com[:/]([^/]+/[^/]+)$#\3#p' | sed -E 's/\.git$//')
  [ -n "$repo" ] || decision ask "could not resolve the GitHub repo for gh pr merge in $dir: pass -R owner/repo"
fi
if [ -z "$num" ]; then
  ref=$(printf '%s' "$cmd" | grep -oE 'pr[[:space:]]+merge([[:space:]]+[^[:space:];&|]+)*' | tr -s ' \t' '\n' | tail -n +3 | grep -vE '^-' | head -1)
  [ -n "$ref" ] && num=$(gh pr view "$ref" -R "$repo" --json number -q .number 2>/dev/null)
fi
[ -n "$num" ] || decision ask "no PR number parsed: run one gh pr merge per command with a literal PR number and -R repo (no loops or shell variables) so REVIEWED + CI can be checked"
data=$(gh pr view "$num" -R "$repo" --json labels,statusCheckRollup 2>/dev/null)
[ -n "$data" ] || decision ask "gh pr view failed for #$num"
rev=$(printf '%s' "$data" | jq -r '[.labels[].name] | index("REVIEWED") // empty')
checks=$(printf '%s' "$data" | jq -c '[.statusCheckRollup[]? | {n:(.name // .context), t:(.startedAt // .createdAt // ""), c:((.conclusion // .state // "") | ascii_upcase), s:((.status // "COMPLETED") | ascii_upcase)}] | group_by(.n) | map(max_by(.t))') || decision ask "could not parse checks for #$num"
total=$(printf '%s' "$checks" | jq 'length')
fail=$(printf '%s' "$checks" | jq '[.[] | select(.c=="FAILURE" or .c=="CANCELLED" or .c=="TIMED_OUT" or .c=="STARTUP_FAILURE" or .c=="ERROR" or .c=="ACTION_REQUIRED")] | length')
pend=$(printf '%s' "$checks" | jq '[.[] | select(.s!="COMPLETED" or .c=="" or .c=="PENDING" or .c=="EXPECTED")] | length')
[ -n "$rev" ] || decision ask "PR #$num lacks REVIEWED label"
[ "${total:-0}" -gt 0 ] || decision ask "PR #$num has no CI checks"
[ "${fail:-1}" = "0" ] || decision ask "PR #$num has ${fail:-?} failing check(s)"
[ "${pend:-1}" = "0" ] || decision ask "PR #$num has ${pend:-?} pending check(s); wait for CI"
decision allow "PR #$num REVIEWED + CI green"
