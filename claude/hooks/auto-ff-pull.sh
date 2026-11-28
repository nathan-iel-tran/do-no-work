#!/bin/bash
set -uo pipefail

run_timed() {
  if command -v gtimeout >/dev/null; then gtimeout 8 "$@"
  elif [ -n "$(type -P timeout)" ]; then command timeout 8 "$@"
  else "$@"
  fi
}

report() {
  jq -n --arg msg "$1" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $msg}}'
  exit 0
}

cwd=$(jq -r '.cwd // empty' 2>/dev/null)
[ -n "$cwd" ] || cwd=$PWD
cd "$cwd" 2>/dev/null || exit 0
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) || exit 0

run_timed git fetch -q 2>/dev/null || report "auto-ff-pull: fetch failed or timed out; repo state vs ${upstream} unknown."

read -r ahead behind < <(git rev-list --left-right --count "HEAD...${upstream}")
[ "$behind" -eq 0 ] && exit 0

if [ -n "$(git status --porcelain)" ]; then
  report "auto-ff-pull: checkout is ${behind} behind ${upstream} but has uncommitted changes; left alone. Tell the user."
fi
if [ "$ahead" -gt 0 ]; then
  report "auto-ff-pull: checkout has diverged from ${upstream} (${ahead} ahead, ${behind} behind); left alone. Tell the user."
fi

if git pull --ff-only -q 2>/dev/null; then
  report "auto-ff-pull: fast-forwarded ${behind} commit(s) from ${upstream}; now at $(git log --oneline -1)."
fi
report "auto-ff-pull: git pull --ff-only failed for ${upstream}; left alone. Tell the user."
