#!/bin/bash
# SessionStart hook: install the repo's pre-commit git hooks when any are missing.
# Runs only when origin is owned by a GitHub user/org in CLAUDE_STOP_GATE_OWNERS (space-separated).
# Env: CLAUDE_PRECOMMIT_INSTALL_TIMEOUT (seconds, default 60).
set -uo pipefail

LIMIT="${CLAUDE_PRECOMMIT_INSTALL_TIMEOUT:-60}"

report() {
  jq -n --arg m "$1" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
  exit 0
}

run_timed() {
  if command -v gtimeout >/dev/null; then gtimeout "$LIMIT" "$@"
  elif [ -n "$(type -P timeout)" ]; then command timeout "$LIMIT" "$@"
  else "$@"
  fi
}

trusted_repo() {
  local url owner
  url=$(git remote get-url origin 2>/dev/null) || return 1
  for owner in ${CLAUDE_STOP_GATE_OWNERS:-}; do
    case "$url" in *github.com[:/]"$owner"/*) return 0 ;; esac
  done
  return 1
}

hook_types() {
  local types
  types=$(awk '
    /^default_install_hook_types:/ {
      line = $0
      sub(/^default_install_hook_types:[[:space:]]*/, "", line)
      if (line ~ /^\[/) { gsub(/[\[\],"'\'']/, " ", line); print line; exit }
      grab = 1; next
    }
    grab && /^[[:space:]]*-[[:space:]]/ { sub(/^[[:space:]]*-[[:space:]]*/, ""); gsub(/["'\'']/, ""); print; next }
    grab && /^[^[:space:]#]/ { exit }
  ' .pre-commit-config.yaml | tr -s ' \n' '  ')
  printf '%s' "${types:-pre-commit}"
}

CWD=$(jq -r '.cwd // empty' 2>/dev/null)
[ -n "$CWD" ] && { cd "$CWD" 2>/dev/null || exit 0; }
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$ROOT" || exit 0
[ -f .pre-commit-config.yaml ] || exit 0

HOOKS_DIR="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/hooks"
MISSING=""
for t in $(hook_types); do
  [ -e "$HOOKS_DIR/$t" ] || MISSING="${MISSING:+$MISSING }$t"
done
[ -n "$MISSING" ] || exit 0
trusted_repo || exit 0

command -v pre-commit >/dev/null || report "precommit-install: $ROOT has .pre-commit-config.yaml but git hook(s) not installed: $MISSING. pre-commit is not on PATH. Tell the user to install it and run: pre-commit install --install-hooks"

ARGS=(install --install-hooks)
for t in $(hook_types); do ARGS+=(--hook-type "$t"); done
OUT=$(run_timed pre-commit "${ARGS[@]}" 2>&1)
RC=$?
if [ "$RC" -eq 0 ]; then
  report "precommit-install: installed git hook(s) ($MISSING) in $ROOT from .pre-commit-config.yaml."
fi
report "precommit-install: pre-commit install failed in $ROOT (exit $RC), hook(s) still missing: $MISSING. Tell the user.
$(printf '%s\n' "$OUT" | tail -n 10)"
