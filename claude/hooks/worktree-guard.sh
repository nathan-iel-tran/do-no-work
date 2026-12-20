#!/bin/bash
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
HERE="$(cd "$(dirname "$0")" && pwd)"
guard_log() { . "$HERE/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
ROOT=$(cd "${HOME:-/nonexistent}/Github" 2>/dev/null && pwd -P) || exit 0

emit() { guard_log worktree-guard "$3" "$1" "${cmd:-$file}" "$cwd"; jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; exit 0; }

fields=$(printf '%s' "$input" | jq -r '[.tool_name // "", .cwd // "", .tool_input.file_path // "", .tool_input.isolation // ""] | join("\u001f")' 2>/dev/null) || exit 0
IFS=$'\x1f' read -r tool cwd file isolation < <(printf '%s\n' "$fields")
[ -n "$cwd" ] || cwd=$PWD

under_root() { case $1 in "$ROOT"|"$ROOT"/*) return 0 ;; esac; return 1; }
canon() { (cd "$1" 2>/dev/null && pwd -P); }

allowlisted() {
  local f="$HERE/push-main-allow.txt" l p
  [ -f "$f" ] || return 1
  while IFS= read -r l; do
    case $l in ''|'#'*) continue ;; esac
    p=$(canon "${l/#\~/$HOME}") || continue
    [ "$p" = "$1" ] && return 0
  done < "$f"
  return 1
}

primary_top() {
  local out gitdir common
  out=$(git -C "$1" rev-parse --path-format=absolute --git-dir --git-common-dir --show-toplevel 2>/dev/null) || return 1
  { read -r gitdir; read -r common; read -r TOP; } < <(printf '%s\n' "$out")
  [ -n "$TOP" ] && [ "$gitdir" = "$common" ] || return 1
  under_root "$TOP" || return 1
  allowlisted "$TOP" && return 1
  return 0
}

worktree_hint() { printf 'implement in a worktree: git -C %s worktree add ../%s-<task> -b <branch>' "$1" "$(basename "$1")"; }

check_edit() {
  [ -n "$file" ] || exit 0
  case $file in /*) ;; *) file="$cwd/$file" ;; esac
  local dir base
  dir=$(canon "$(dirname "$file")") || exit 0
  under_root "$dir" || exit 0
  base=$(basename "$file")
  [ -e "$dir/$base" ] || exit 0
  primary_top "$dir" || exit 0
  git -C "$TOP" ls-files --error-unmatch -- "$dir/$base" >/dev/null 2>&1 || exit 0
  emit ask "worktree-guard: $base is tracked in the primary checkout $TOP, where the owner edits live. $(worktree_hint "$TOP"). Approve only for a trivial single-file edit." tracked-edit
}

GIT_ARGS='([[:space:]]+(-C[[:space:]]+[^[:space:]]+|-c[[:space:]]+[^[:space:]]+|--no-pager|-P))*'
STASH='stash([[:space:]]*($|[;&|)])|[[:space:]]+(push|save|pop|apply|drop|clear|branch|create|store|-[^[:space:]]+))'
GIT_MUT="(^|[;&|(]|then|do)[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*git${GIT_ARGS}[[:space:]]+(${STASH}|(checkout|switch|reset|restore|commit)([[:space:]]|\$))"

check_bash() {
  local cmd stripped dir
  cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // ""' 2>/dev/null) || exit 0
  case $cmd in *git*) ;; *) exit 0 ;; esac
  case $cmd in *stash*|*checkout*|*switch*|*reset*|*restore*|*commit*) ;; *) exit 0 ;; esac
  if command -v python3 >/dev/null 2>&1 && [ -f "$HERE/push-guard.py" ]; then
    stripped=$(printf '%s' "$input" | python3 "$HERE/push-guard.py" --strip 2>/dev/null) || stripped=$cmd
  else
    stripped=$cmd
  fi
  [[ $stripped =~ $GIT_MUT ]] || exit 0
  dir=$cwd
  if [[ ${BASH_REMATCH[0]} =~ -C[[:space:]]+([^[:space:]]+) ]]; then
    dir=${BASH_REMATCH[1]//[\"\']/}
    case $dir in /*) ;; *) dir="$cwd/$dir" ;; esac
  fi
  dir=$(canon "$dir") || exit 0
  under_root "$dir" || exit 0
  primary_top "$dir" || exit 0
  [ -n "$(git -C "$TOP" status --porcelain --untracked-files=no 2>/dev/null)" ] || exit 0
  emit ask "worktree-guard: this git command rewrites the dirty primary checkout $TOP, where the owner has uncommitted work. $(worktree_hint "$TOP"). Never stash, switch, reset or commit over changes you did not make." dirty-primary
}

default_branch() {
  local d
  d=$(git -C "$1" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) && { printf '%s' "${d#origin/}"; return 0; }
  for d in main master; do
    git -C "$1" rev-parse --verify -q "refs/remotes/origin/$d" >/dev/null 2>&1 && { printf '%s' "$d"; return 0; }
  done
  return 1
}

fetch_origin() {
  local pid killer rc
  GIT_TERMINAL_PROMPT=0 git -C "$1" fetch -q origin >/dev/null 2>&1 &
  pid=$!
  { sleep 8; kill "$pid" 2>/dev/null; } >/dev/null 2>&1 &
  killer=$!
  wait "$pid"; rc=$?
  kill "$killer" 2>/dev/null
  return "$rc"
}

check_agent() {
  [ "$isolation" = worktree ] || exit 0
  local dir def cur behind
  dir=$(canon "$cwd") || exit 0
  under_root "$dir" || exit 0
  primary_top "$dir" || exit 0
  def=$(default_branch "$TOP") || exit 0
  cur=$(git -C "$TOP" branch --show-current 2>/dev/null)
  if [ "$cur" != "$def" ]; then
    emit deny "worktree-guard: a worktree agent branches from the primary checkout $TOP, which is on '${cur:-detached HEAD}', not $def. Fix: git -C $TOP fetch && git -C $TOP switch $def" agent-wrong-branch
  fi
  fetch_origin "$TOP" || exit 0
  behind=$(git -C "$TOP" rev-list --count "HEAD..origin/$def" 2>/dev/null) || exit 0
  [ "${behind:-0}" -gt 0 ] || exit 0
  emit deny "worktree-guard: the primary checkout $TOP is $behind commit(s) behind origin/$def, so a worktree agent would start from a stale base. Fix: git -C $TOP pull --ff-only" agent-stale-base
}

case $tool in
  Edit|Write|MultiEdit) check_edit ;;
  Bash) check_bash ;;
  Agent) check_agent ;;
esac
exit 0
