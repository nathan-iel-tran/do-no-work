#!/bin/bash
# Plain stdout from a SessionStart hook is added to the context: https://code.claude.com/docs/en/hooks
DIGEST="${COMPACT_DIGEST:-$HOME/.claude/compact-digest.md}"
input=$(cat 2>/dev/null)
cwd=$(printf '%s' "$input" | sed -n 's/.*"cwd"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
[ -d "$cwd" ] || cwd="$PWD"
if [ -r "$DIGEST" ]; then
  cat "$DIGEST" 2>/dev/null
fi
if [ -r "$cwd/.claude/HANDOFF.md" ]; then
  printf '\nSESSION HANDOFF (%s/.claude/HANDOFF.md, first 30 lines; git log/status wins if they disagree):\n' "$cwd"
  head -n 30 "$cwd/.claude/HANDOFF.md" 2>/dev/null
fi
exit 0
