#!/bin/bash
set -uo pipefail
input=$(cat)
grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  guard_log gate-self-merge deps-missing ask "$input" ""
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"gate-self-merge: jq or python3 missing, prompting."}}'
  exit 0
fi
decision() { [ "$1" = allow ] || guard_log gate-self-merge "$3" "$1" "${cmd:-$input}" "$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"; jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; exit 0; }
cmd=$(printf '%s' "$input" | python3 "$(dirname "$0")/push-guard.py" --strip) || decision ask "gate-self-merge: push-guard --strip failed" strip-failed
MERGE_FLAG='-{1,2}[A-Za-z][A-Za-z0-9-]*(=[^[:space:];&|]+|[[:space:]]+[^-[:space:];&|][^[:space:];&|]*)?'
MERGE_BODY="gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+merge"
printf '%s' "$cmd" | grep_drain -Eq "$MERGE_BODY([[:space:]]|\$)"
merge_rc=$?
[ "$merge_rc" -ne 1 ] || exit 0
[ "$merge_rc" -eq 0 ] || decision ask "gate-self-merge: grep failed scanning for gh pr merge" scan-failed
[ "$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]]|\$)" | wc -l)" -eq 1 ] || decision ask "one gh pr merge per command" multi-merge
seg=$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]][^;&|]*)?" | awk 'NR == 1')
after=$(printf '%s' "$seg" | sed -E "s/^gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+merge//")
num=$(printf '%s' "$after" | grep -oE '^[[:space:]]+[0-9]+' | grep -oE '[0-9]+' | awk 'NR == 1')
repo=$(printf '%s' "$seg" | grep -oE '(-R|--repo)[[:space:]=]+[^[:space:];&|]+' | awk 'NR == 1' | sed -E 's/^(-R|--repo)[[:space:]=]+//')
if [ -z "$repo" ]; then
  pre=$(printf '%s' "$cmd" | python3 -c 'import re,sys; print(re.split(r"gh\s+pr\b", sys.stdin.read(), maxsplit=1)[0])')
  printf '%s' "$pre" | grep_drain -Eq '(^|[;&|[:space:]])pushd[[:space:]]'
  [ "$?" -ne 1 ] && decision ask "pushd with gh pr merge: pass -R owner/repo" pushd
  cds=$(printf '%s' "$pre" | grep -oE '(^|[;&|[:space:]])cd[[:space:]]+[^[:space:];&|]+' | sed -E 's/^[;&|[:space:]]*cd[[:space:]]+//')
  [ "$(printf '%s' "$cds" | grep -c .)" -le 1 ] || decision ask "several cd with gh pr merge: pass -R owner/repo" multi-cd
  dir=$(printf '%s' "$input" | jq -r '.cwd // empty')
  [ -n "$dir" ] || dir=$PWD
  if [ -n "$cds" ]; then
    target=$(printf '%s' "$cds" | sed -E "s/^['\"]//; s/['\"]\$//; s|^~|$HOME|")
    case "$target" in /*) dir=$target ;; *) dir="$dir/$target" ;; esac
  fi
  url=$(git -C "$dir" remote get-url origin 2>/dev/null)
  repo=$(printf '%s' "$url" | sed -nE 's#^(https://|ssh://)?([^@/]+@)?github\.com[:/]([^/]+/[^/]+)$#\3#p' | sed -E 's/\.git$//')
  [ -n "$repo" ] || decision ask "could not resolve the GitHub repo for gh pr merge in $dir: pass -R owner/repo" repo-unresolved
fi
ref_used=0
if [ -z "$num" ]; then
  ref=$(printf '%s' "$after" | tr -s ' \t' '\n' | grep -vE '^-|^$' | awk 'NR == 1')
  [ -n "$ref" ] && ref_used=1 && num=$(gh pr view "$ref" -R "$repo" --json number -q .number 2>/dev/null)
fi
[ -n "$num" ] || decision ask "no PR number parsed: run one gh pr merge per command with a literal PR number and -R repo (no loops or shell variables) so REVIEWED + CI can be checked" no-pr-number
data=$(gh pr view "$num" -R "$repo" --json labels,statusCheckRollup,headRefOid,baseRefName 2>/dev/null)
[ -n "$data" ] || decision ask "gh pr view failed for #$num" gh-view-failed
rev=$(printf '%s' "$data" | jq -r '[.labels[].name] | index("REVIEWED") // empty')
checks=$(printf '%s' "$data" | jq -c '[.statusCheckRollup[]? | {n:(.name // .context), t:(.startedAt // .createdAt // ""), c:((.conclusion // .state // "") | ascii_upcase), s:((.status // "COMPLETED") | ascii_upcase)}] | group_by(.n) | map(max_by(.t))') || decision ask "could not parse checks for #$num" checks-parse
total=$(printf '%s' "$checks" | jq 'length')
fail=$(printf '%s' "$checks" | jq '[.[] | select(.c=="FAILURE" or .c=="CANCELLED" or .c=="TIMED_OUT" or .c=="STARTUP_FAILURE" or .c=="ERROR" or .c=="ACTION_REQUIRED")] | length')
pend=$(printf '%s' "$checks" | jq '[.[] | select(.s!="COMPLETED" or .c=="" or .c=="PENDING" or .c=="EXPECTED")] | length')
DNW_REPO=nathan-iel-tran/do-no-work
independent_review_ok() {
  [ "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" = "$DNW_REPO" ] || return 1
  [ "$ref_used" = 0 ] || return 1
  local head base status req unmet me
  base=$(printf '%s' "$data" | jq -r '.baseRefName // empty') || return 1
  [ "$base" = main ] || return 1
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || return 1
  printf '%s' "$seg" | grep -Eq -- '(^|[[:space:]])--auto([[:space:]=]|$)' && return 1
  [ "$(printf '%s' "$seg" | grep -oE -- '--match-head-commit' | wc -l)" -eq 1 ] || return 1
  printf '%s' "$seg" | grep -Eq -- "--match-head-commit[[:space:]=]+$head([[:space:]]|\$)" || return 1
  me=$(gh api user 2>/dev/null | jq -r '.login // empty') || return 1
  [ -n "$me" ] || return 1
  status=$(gh api "repos/$repo/commits/$head/statuses?per_page=100" 2>/dev/null) || return 1
  printf '%s' "$status" | jq -e --arg me "$me" '[.[] | select(.context=="independent-review")] | sort_by(.id) | last | (.state=="success" and .creator.login==$me and .creator.type=="User")' >/dev/null 2>&1 || return 1
  req=$(gh api "repos/$repo/rules/branches/$base" 2>/dev/null | jq -c '[.[] | select(.type=="required_status_checks") | .parameters.required_status_checks[].context] | unique') || return 1
  [ "$(printf '%s' "$req" | jq 'length' 2>/dev/null)" -gt 0 ] 2>/dev/null || return 1
  unmet=$(printf '%s' "$checks" | jq --argjson req "$req" '[$req[] as $r | select(([.[] | select(.n==$r and .s=="COMPLETED" and (.c=="SUCCESS" or .c=="SKIPPED" or .c=="NEUTRAL"))] | length) == 0)] | length') || return 1
  [ "$unmet" = "0" ] || return 1
  IR_HEAD=$head
}
[ -n "$rev" ] || decision ask "PR #$num lacks REVIEWED label" not-reviewed
[ "${total:-0}" -gt 0 ] || decision ask "PR #$num has no CI checks" no-checks
if [ "${fail:-1}" != "0" ] || [ "${pend:-1}" != "0" ]; then
  independent_review_ok && decision allow "PR #$num REVIEWED + independent review on ${IR_HEAD:0:12} + required checks green"
  [ "${fail:-1}" = "0" ] || decision ask "PR #$num has ${fail:-?} failing check(s)" failing-checks
  decision ask "PR #$num has ${pend:-?} pending check(s); wait for CI" pending-checks
fi
decision allow "PR #$num REVIEWED + CI green"
