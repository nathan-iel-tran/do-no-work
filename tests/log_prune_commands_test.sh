#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$REPO/claude/commands/log.md"
PRUNE="$REPO/claude/commands/prune.md"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

commit_step=$(awk '/^### [0-9]+\. Commit all changes/{f=1;next} /^### /{f=0} f' "$PRUNE")

check "log.md runs /prune" 'grep -q "/prune" "$LOG"'
check "log.md runs prune before Report" '[ "$(grep -n "/prune" "$LOG" | head -1 | cut -d: -f1)" -lt "$(grep -n "^### .*Report" "$LOG" | cut -d: -f1)" ]'
check "prune.md calls safe-worktree-remove --sweep" 'grep -q "safe-worktree-remove --sweep" "$PRUNE"'
check "prune.md mentions --dry-run as an option" 'grep -q -- "--dry-run" "$PRUNE"'
check "prune.md commit step found" '[ -n "$commit_step" ]'
check "prune.md commit step has no && chains" '! printf "%s\n" "$commit_step" | grep -q "&&"'
check "prune.md never pushes non-kb repos to main" 'printf "%s\n" "$commit_step" | grep -q "gh pr create"'

exit $fail
