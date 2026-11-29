#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
STATS="$REPO/bin/dnw-guard-stats"
fail=0
tmp="$(mktemp -d)"
export HOME="$tmp/home"
mkdir -p "$HOME/.claude" "$tmp/work/my-repo"
echo full > "$HOME/.claude/autonomy-level"
LOG="$tmp/guard.jsonl"
export CLAUDE_GUARD_LOG="$LOG"

check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
field() { tail -n 1 "$LOG" | jq -r ".$1"; }
run_gate() { jq -nc --arg c "$1" --arg d "$tmp/work/my-repo" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOKS/autonomy-gate.sh" 2>"$tmp/err"; }

cmd='git push origin main # token-looking-text-xyz'
want_sha=$(printf '%s' "$cmd" | sha256sum | cut -c1-12)
out=$(run_gate "$cmd")
check "deny decision unchanged" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
check "one line appended" "[ \"\$(wc -l < '$LOG')\" = 1 ]"
check "line is valid JSON with six fields" "[ \"\$(tail -n 1 '$LOG' | jq -r 'keys | join(\",\")')\" = 'cmd_sha,cwd_repo,decision,hook,rule,ts' ]"
check "hook and decision recorded" "[ \"\$(field hook)\" = autonomy-gate ] && [ \"\$(field decision)\" = deny ]"
check "rule id recorded" "[ \"\$(field rule)\" = push-main ]"
check "cmd_sha is first 12 hex of sha256" "[ \"\$(field cmd_sha)\" = '$want_sha' ]"
check "cwd_repo is the basename" "[ \"\$(field cwd_repo)\" = my-repo ]"
check "ts is UTC ISO 8601" "field ts | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\$'"
check "raw command never written" "! grep -q 'token-looking-text-xyz' '$LOG'"
check "no stderr noise on success" "[ ! -s '$tmp/err' ]"

before=$(wc -l < "$LOG")
run_gate 'git status' >/dev/null
check "allow path writes nothing" "[ \"\$(wc -l < '$LOG')\" = '$before' ]"

run_gate 'cp x ~/.claude/hooks/autonomy-gate.sh' >/dev/null
check "ask path logged as ask" "[ \"\$(field decision)\" = ask ] && [ \"\$(field rule)\" = hook-write ]"

jq -nc '{tool_input:{command:"gh pr merge 5 && gh pr merge 6"},cwd:"/x/y"}' | bash "$HOOKS/gate-self-merge.sh" >/dev/null 2>&1
check "gate-self-merge ask logged" "[ \"\$(field hook)\" = gate-self-merge ] && [ \"\$(field rule)\" = multi-merge ] && [ \"\$(field decision)\" = ask ]"

jq -nc '{tool_input:{file_path:"/a/b/.eslintrc.json"},cwd:"/x/lint"}' | bash "$HOOKS/protect-lint-config.sh" >/dev/null 2>&1
check "protect-lint-config ask logged" "[ \"\$(field hook)\" = protect-lint-config ] && [ \"\$(field cwd_repo)\" = lint ]"

tok="gh$(printf p)_$(printf 'a%.0s' $(seq 40))"
jq -nc --arg c "echo $tok" '{tool_input:{command:$c},cwd:"/x/sec"}' | bash "$HOOKS/block-secrets.sh" >/dev/null 2>&1
check "block-secrets deny logged" "[ \"\$(field hook)\" = block-secrets ] && [ \"\$(field rule)\" = secret-detected ] && [ \"\$(field decision)\" = deny ]"
check "secret value never written" "! grep -q '$tok' '$LOG'"

rc=0
got=$(jq -nc '{tool_input:{command:"git push origin main"},cwd:"/x"}' | CLAUDE_GUARD_LOG=/proc/nope/guard.jsonl bash "$HOOKS/autonomy-gate.sh" 2>"$tmp/err" | jq -r .hookSpecificOutput.permissionDecision) || rc=$?
check "unwritable log keeps the decision and exit code" "[ $rc -eq 0 ] && [ '$got' = deny ]"
check "unwritable log warns once on stderr" "[ \"\$(grep -c '^guard-log:' '$tmp/err')\" = 1 ]"

rc=0
got=$(jq -nc '{tool_input:{command:"gh pr merge 5 && gh pr merge 6"},cwd:"/x"}' | CLAUDE_GUARD_LOG=/proc/nope/guard.jsonl bash "$HOOKS/gate-self-merge.sh" 2>"$tmp/err" | jq -r .hookSpecificOutput.permissionDecision) || rc=$?
check "shell hook keeps decision when log unwritable" "[ $rc -eq 0 ] && [ '$got' = ask ] && [ \"\$(grep -c '^guard-log:' '$tmp/err')\" = 1 ]"

default_home="$tmp/h2"; mkdir -p "$default_home/.claude"
jq -nc '{tool_input:{command:"git push origin main"},cwd:"/x"}' | env -u CLAUDE_GUARD_LOG HOME="$default_home" bash "$HOOKS/autonomy-gate.sh" >/dev/null 2>&1
check "default path is ~/.claude/guard-log.jsonl" "[ -s '$default_home/.claude/guard-log.jsonl' ]"

stats_log="$tmp/stats.jsonl"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
old=$(date -u -d '30 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-30d +%Y-%m-%dT%H:%M:%SZ)
mid=$(date -u -d '10 days ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-10d +%Y-%m-%dT%H:%M:%SZ)
line() { printf '{"ts":"%s","hook":"%s","rule":"%s","decision":"%s","cmd_sha":"aaaaaaaaaaaa","cwd_repo":"r"}\n' "$@"; }
{
  line "$now" gate-self-merge not-reviewed ask
  line "$now" autonomy-gate push-main deny
  line "$now" autonomy-gate push-main deny
  line "$now" autonomy-gate push-main deny
  line "$mid" autonomy-gate push-main deny
  line "$old" worktree-guard tracked-edit ask
  echo 'not json'
} > "$stats_log"
out=$(CLAUDE_GUARD_LOG="$stats_log" "$STATS" 2>"$tmp/err")
export out
check "stats: highest count first" "[ \"\$(printf '%s\n' \"\$out\" | sed -n 2p | awk '{print \$1, \$2, \$3, \$4}')\" = '3 autonomy-gate push-main deny' ]"
check "stats: one row per hook/rule/decision" "[ \"\$(printf '%s\n' \"\$out\" | wc -l)\" = 3 ]"
check "stats: default window is 7 days" "! printf '%s' \"\$out\" | grep -q worktree-guard && printf '%s\n' \"\$out\" | sed -n 2p | grep -q '^3 '"
check "stats: unparseable line reported on stderr" "grep -q 'skipped 1 unparseable' '$tmp/err'"
check "stats: -d widens the window" "CLAUDE_GUARD_LOG='$stats_log' '$STATS' -d 14 2>/dev/null | sed -n 2p | grep -q '^4 '"
check "stats: --days includes old entries" "CLAUDE_GUARD_LOG='$stats_log' '$STATS' --days 60 2>/dev/null | grep -q worktree-guard"
check "stats: missing log is not an error" "CLAUDE_GUARD_LOG='$tmp/none' '$STATS' | grep -q 'no guard log'"
check "stats: -h prints usage" "'$STATS' -h | grep -q '^Usage:'"
check "stats: bad days rejected" "! '$STATS' -d abc >/dev/null 2>&1"

exit $fail
