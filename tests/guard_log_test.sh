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
lines() { awk 'END{print NR}' "$1"; }
sha12() { { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-12; }
field() { tail -n 1 "$LOG" | jq -r ".$1"; }
run_gate() { jq -nc --arg c "$1" --arg d "$tmp/work/my-repo" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOKS/autonomy-gate.sh" 2>"$tmp/err"; }

cmd='git push origin main # token-looking-text-xyz'
want_sha=$(printf '%s' "$cmd" | sha12)
out=$(run_gate "$cmd")
check "deny decision unchanged" "[ \"\$(printf '%s' \"\$out\" | jq -r .hookSpecificOutput.permissionDecision)\" = deny ]"
check "one line appended" "[ \"\$(lines '$LOG')\" = 1 ]"
check "line is valid JSON with six fields" "[ \"\$(tail -n 1 '$LOG' | jq -r 'keys | join(\",\")')\" = 'cmd_sha,cwd_repo,decision,hook,rule,ts' ]"
check "hook and decision recorded" "[ \"\$(field hook)\" = autonomy-gate ] && [ \"\$(field decision)\" = deny ]"
check "rule id recorded" "[ \"\$(field rule)\" = push-main ]"
check "cmd_sha is first 12 hex of sha256" "[ \"\$(field cmd_sha)\" = '$want_sha' ]"
check "cwd_repo is the basename" "[ \"\$(field cwd_repo)\" = my-repo ]"
check "ts is UTC ISO 8601" "field ts | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\$'"
check "raw command never written" "! grep -q 'token-looking-text-xyz' '$LOG'"
check "no stderr noise on success" "[ ! -s '$tmp/err' ]"

before=$(lines "$LOG")
run_gate 'git status' >/dev/null
check "allow path writes nothing" "[ \"\$(lines '$LOG')\" = '$before' ]"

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
check "stats: one row per hook/rule/decision" "[ \"\$(printf '%s\n' \"\$out\" | awk 'END{print NR}')\" = 3 ]"
check "stats: default window is 7 days" "! printf '%s' \"\$out\" | grep -q worktree-guard && printf '%s\n' \"\$out\" | sed -n 2p | grep -q '^3 '"
check "stats: unparseable line reported on stderr" "grep -q 'skipped 1 unparseable' '$tmp/err'"
check "stats: -d widens the window" "CLAUDE_GUARD_LOG='$stats_log' '$STATS' -d 14 2>/dev/null | sed -n 2p | grep -q '^4 '"
check "stats: --days includes old entries" "CLAUDE_GUARD_LOG='$stats_log' '$STATS' --days 60 2>/dev/null | grep -q worktree-guard"
check "stats: missing log is not an error" "CLAUDE_GUARD_LOG='$tmp/none' '$STATS' | grep -q 'no guard log'"
check "stats: -h prints usage" "'$STATS' -h | grep -q '^Usage:'"
check "stats: bad days rejected" "! '$STATS' -d abc >/dev/null 2>&1"


lone=$(printf '\\ud800')
sur_json=$(printf '{"tool_input":{"command":"git push origin main # %s"},"cwd":"/x/r"}' "$lone")
one_json() { [ "$(printf '%s\n' "$1" | awk 'END{print NR}')" = 1 ] && printf '%s' "$1" | jq -e 'select(.hookSpecificOutput.permissionDecision != null)' >/dev/null; }
dec() { printf '%s' "$1" | jq -r '.hookSpecificOutput.permissionDecision'; }

nohelp="$tmp/nohelp"; mkdir -p "$nohelp"
cp "$HOOKS"/{autonomy-gate.sh,autonomy_gate.py,push-guard.py,gate-self-merge.sh,block-secrets.sh,protect-lint-config.sh,worktree-guard.sh} "$nohelp/"
gp="$tmp/Gh"; mkdir -p "$gp"
export GP_HOME="$tmp/wthome"; mkdir -p "$GP_HOME/Github"
git init -q "$GP_HOME/Github/app"; echo a > "$GP_HOME/Github/app/t.txt"
git -C "$GP_HOME/Github/app" add t.txt
git -c user.name=t -c user.email=t@e.x -C "$GP_HOME/Github/app" commit -q -m i
wt_json=$(jq -nc --arg f "$GP_HOME/Github/app/t.txt" --arg d "$GP_HOME/Github/app" '{tool_name:"Edit",tool_input:{file_path:$f},cwd:$d}')
tok2="gh$(printf p)_$(printf 'b%.0s' $(seq 40))"
sec_json=$(jq -nc --arg c "echo $tok2" '{tool_input:{command:$c},cwd:"/x/s"}')
merge_json='{"tool_input":{"command":"gh pr merge 5 && gh pr merge 6"},"cwd":"/x/y"}'
push_json='{"tool_input":{"command":"git push origin main"},"cwd":"/x/y"}'
lint_json='{"tool_input":{"file_path":"/a/.eslintrc.json"},"cwd":"/x/l"}'

: > "$LOG"
out=$(HOME="$GP_HOME" bash "$HOOKS/worktree-guard.sh" <<<"$wt_json" 2>/dev/null) || true
check "worktree-guard ask logged" "[ \"\$(dec \"\$out\")\" = ask ] && [ \"\$(field hook)\" = worktree-guard ] && [ \"\$(field rule)\" = tracked-edit ] && [ \"\$(field cwd_repo)\" = app ]"

for case in "autonomy-gate.sh|$push_json|deny" "autonomy-gate.sh|$sur_json|deny" "gate-self-merge.sh|$merge_json|ask" "block-secrets.sh|$sec_json|deny" "protect-lint-config.sh|$lint_json|ask"; do
  IFS='|' read -r h j want <<<"$case"
  got=$(HOME="$tmp/home" bash "$nohelp/$h" <<<"$j" 2>"$tmp/err") || true
  check "$h without helper still decides $want" "[ \"\$(dec \"\$got\")\" = $want ] && grep -q '^guard-log:' '$tmp/err'"
done
got=$(HOME="$GP_HOME" bash "$nohelp/worktree-guard.sh" <<<"$wt_json" 2>"$tmp/err") || true
check "worktree-guard without helper still asks" "[ \"\$(dec \"\$got\")\" = ask ] && grep -q '^guard-log:' '$tmp/err'"

for h in autonomy-gate.sh gate-self-merge.sh block-secrets.sh; do
  case $h in gate-self-merge.sh) j=$merge_json ;; block-secrets.sh) j=$sec_json ;; *) j=$push_json ;; esac
  got=$(bash "$HOOKS/$h" <<<"$j" 2>/dev/null) || true
  check "$h stdout is exactly one decision line with logging ok" "one_json \"\$got\""
  got=$(CLAUDE_GUARD_LOG=/proc/nope/g.jsonl bash "$HOOKS/$h" <<<"$j" 2>/dev/null) || true
  check "$h stdout is exactly one decision line when logging fails" "one_json \"\$got\""
done

got=$(CLAUDE_GUARD_LOG=/proc/nope/g.jsonl bash "$nohelp/autonomy-gate.sh" <<<"$sur_json" 2>/dev/null) || true
check "surrogate command with failing log: one deny line" "one_json \"\$got\" && [ \"\$(dec \"\$got\")\" = deny ]"
: > "$LOG"
bash "$HOOKS/autonomy-gate.sh" <<<"$sur_json" >/dev/null 2>&1 || true
check "surrogate command is still logged" "[ \"\$(lines '$LOG')\" = 1 ] && tail -n 1 '$LOG' | jq -e .cmd_sha >/dev/null"

weird=$(jq -nc '{tool_input:{command:"git push origin main"},cwd:"/x/a\"b\nc\\d"}')
empty=$(jq -nc '{tool_input:{command:"git push origin main"},cwd:""}')
for j in "$weird" "$empty"; do
  : > "$LOG"
  got=$(bash "$HOOKS/autonomy-gate.sh" <<<"$j" 2>/dev/null) || true
  check "autonomy-gate odd cwd: stdout one deny line, log line valid JSON" "one_json \"\$got\" && [ \"\$(lines '$LOG')\" = 1 ] && tail -n 1 '$LOG' | jq -e '.cwd_repo | type == \"string\"' >/dev/null"
done
for j in "$(jq -nc '{tool_input:{command:"gh pr merge 5 && gh pr merge 6"},cwd:"/x/a\"b\nc"}')" "$(jq -nc '{tool_input:{command:"gh pr merge 5 && gh pr merge 6"},cwd:""}')"; do
  : > "$LOG"
  got=$(bash "$HOOKS/gate-self-merge.sh" <<<"$j" 2>/dev/null) || true
  check "gate-self-merge odd cwd: one ask line, log valid" "one_json \"\$got\" && tail -n 1 '$LOG' | jq -e '.cwd_repo | type == \"string\"' >/dev/null"
done

relwork="$tmp/rel"; mkdir -p "$relwork"
for h in autonomy-gate.sh gate-self-merge.sh; do
  case $h in gate-self-merge.sh) j=$merge_json ;; *) j=$push_json ;; esac
  (cd "$relwork" && env -u CLAUDE_GUARD_LOG HOME= bash "$HOOKS/$h" <<<"$j" >"$tmp/o" 2>"$tmp/err") || true
  check "$h with empty HOME logs nothing, warns once, no .claude dir" "[ -z \"\$(ls -A '$relwork')\" ] && [ \"\$(grep -c '^guard-log:' '$tmp/err')\" = 1 ] && one_json \"\$(cat '$tmp/o')\""
  (cd "$relwork" && CLAUDE_GUARD_LOG=rel/g.jsonl bash "$HOOKS/$h" <<<"$j" >"$tmp/o" 2>"$tmp/err") || true
  check "$h with relative log path logs nothing, warns once" "[ -z \"\$(ls -A '$relwork')\" ] && [ \"\$(grep -c '^guard-log:' '$tmp/err')\" = 1 ] && one_json \"\$(cat '$tmp/o')\""
done

nosha="$tmp/nosha"; mkdir -p "$nosha"
for b in jq cat dirname grep bash; do ln -sf "$(command -v "$b")" "$nosha/$b"; done
: > "$LOG"
got=$(PATH="$nosha" bash "$HOOKS/block-secrets.sh" <<<"$sec_json" 2>"$tmp/err") || true
check "no sha tool: block-secrets still denies, warns, writes nothing" "[ \"\$(dec \"\$got\")\" = deny ] && grep -q 'no sha256 tool' '$tmp/err' && [ ! -s '$LOG' ]"

stub="$tmp/stub"; mkdir -p "$stub"
for b in jq cat dirname bash ps tr; do ln -sf "$(command -v "$b")" "$stub/$b"; done
printf '#!/bin/bash\nkill -TERM "$(ps -o ppid= -p "$PPID" | tr -d " ")"\nsleep 1\nexit 0\n' > "$stub/grep"; chmod +x "$stub/grep"
got=$(CLAUDE_GUARD_LOG=/proc/nope/g.jsonl PATH="$stub" bash "$HOOKS/block-secrets.sh" <<<"$sec_json" 2>"$tmp/err") || true
check "block-secrets EXIT trap fails closed with an unwritable log" "one_json \"\$got\" && [ \"\$(dec \"\$got\")\" = deny ] && printf '%s' \"\$got\" | grep -q 'failed unexpectedly'"

exit $fail
