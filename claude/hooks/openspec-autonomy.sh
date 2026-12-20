#!/bin/bash
# No output means no decision, and the most restrictive decision across hooks wins: https://code.claude.com/docs/en/hooks
set -uo pipefail

input=$(cat)
{ IFS= read -r cwd; IFS= read -r -d '' cmd; } < <(printf '%s' "$input" | jq -r '(.cwd // ""), (.tool_input.command // "")' 2>/dev/null)
cmd=${cmd%"${cmd##*[!$'\n']}"}
[ -n "$cmd" ] && [ -n "$cwd" ] || exit 0

f="$HOME/.claude/autonomy-level"
level=full; [ -e "$f" ] && { level=$(<"$f") 2>/dev/null; level=${level//[[:space:]]/}; }
[ "$level" = "full" ] || exit 0

is_openspec() {
  local top=$1
  [ -d "$top" ] || return 1
  top=$(cd -P -- "$top" 2>/dev/null && pwd -P) || return 1
  while [ ! -e "$top/.git" ]; do
    [ "$top" = / ] && return 1
    top=${top%/*}; top=${top:-/}
  done
  [ -f "$top/openspec/config.yaml" ]
}

lead=""; first=${cmd%%$'\n'*}
[[ $first =~ ^[[:space:]]*cd[[:space:]]+([^[:space:];\&|]+) ]] && lead=${BASH_REMATCH[1]}
lead="${lead/#\~/$HOME}"
if [ -n "$lead" ]; then
  case "$lead" in /*) ;; *) lead="$cwd/$lead" ;; esac
  is_openspec "$lead" || exit 0
else
  is_openspec "$cwd" || exit 0
fi

cdre='(^|[^[:alnum:]_])(cd|git[[:space:]]+-C)[[:space:]]+([^[:space:];&|)]+)'
rest=$cmd
while [[ $rest =~ $cdre ]]; do
  d=${BASH_REMATCH[3]}; rest=${rest#*"${BASH_REMATCH[0]}"}
  d="${d/#\~/$HOME}"; d="${d%\"}"; d="${d#\"}"; d="${d%\'}"; d="${d#\'}"
  case "$d" in /*) ;; *) d="$cwd/$d" ;; esac
  case "$d" in /tmp/*) continue ;; esac
  is_openspec "$d" || exit 0
done

hard='(^|[;&|(`[:space:]])(rm|sudo|dd|mkfs|shred|ssh|scp|rsync)([[:space:]]|$)'
hard+='|git[^;&|]*push[^;&|]*[[:space:]:/](main|master)([[:space:]]|$)'
hard+='|git[^;&|]*push[^;&|]*[[:space:]](-f|--force)([[:space:]]|$)'
hard+='|git[^;&|]*reset[[:space:]]+--hard|git[[:space:]]+clean'
hard+='|gh[^;&|]*--admin|gh[[:space:]]+release|gh[[:space:]]+workflow[[:space:]]+run|gh[[:space:]]+api'
hard+='|gh[[:space:]]+repo[[:space:]]+(delete|edit|rename)|gh[[:space:]]+secret'
hard+='|npm[[:space:]]+publish|wrangler[^;&|]*(deploy|publish|delete)|docker[[:space:]]+(push|rm|system)'
hard+='|curl[^;&|]*\|[[:space:]]*(ba)?sh|make[[:space:]]+release'
hard+='|\.claude/(settings|autonomy-level|hooks/)|settings(\.local)?\.json'
hard+='|(^|[^[:alnum:]_])(pass|mail)[[:space:]]|send_message|sendmail'
[[ $cmd =~ $hard ]] && exit 0

case "$cmd" in *'|'*|*'`'*|*'$('*|*'>'*|*'<'*|*$'\n'*) exit 0 ;; esac
case "${cmd//&&/}" in *'&'*) exit 0 ;; esac
[[ $cmd =~ --(upload-pack|receive-pack|exec|output)([=[:space:]]|$) ]] && exit 0
allow='^(cd [^[:space:]]+|git (add|commit|rebase|fetch|pull|switch|checkout|branch|worktree|status|log|diff|show|stash|push)|gh pr (create|view|edit|checks|list|comment|diff)|openspec|npm (test|ci|run (test|lint|build|typecheck))|pytest|uv run (pytest|ruff)|go (test|vet|build)|make (test|lint))([[:space:]]|$)'
segs=${cmd//&&/$'\n'}; segs=${segs//;/$'\n'}
checked=0
while IFS= read -r seg; do
  seg="${seg#"${seg%%[![:space:]]*}"}"
  [ -z "$seg" ] && continue
  [[ $seg =~ $allow ]] || exit 0
  checked=$((checked + 1))
done < <(printf '%s\n' "$segs")
[ "$checked" -gt 0 ] || exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"openspec-autonomy: OpenSpec repo, reversible command"}}\n'
exit 0
