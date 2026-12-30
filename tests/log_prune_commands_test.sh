#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$REPO/claude/commands/log.md"
PRUNE="$REPO/claude/commands/prune.md"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
line_of() { grep -n "$1" "$2" | head -1 | cut -d: -f1; }

commit_step=$(awk '/^### [0-9]+\. Commit all changes/{f=1;next} /^### /{f=0} f' "$PRUNE")
sweep_step=$(awk '/^### [0-9]+\. Sweep dead worktrees/{f=1;next} /^### /{f=0} f' "$PRUNE")
log_report=$(awk '/^### [0-9]+\. Report/{f=1;next} /^### /{f=0} f' "$LOG")

check "log.md runs /prune" 'grep -q "/prune" "$LOG"'
check "log.md runs prune before Report" '[ "$(line_of "/prune" "$LOG")" -lt "$(line_of "^### .*Report" "$LOG")" ]'
check "log.md Report includes prune output" 'printf "%s\n" "$log_report" | grep -q "/prune"'
check "prune.md sweep step found" '[ -n "$sweep_step" ]'
check "prune.md calls safe-worktree-remove --sweep" 'printf "%s\n" "$sweep_step" | grep -q "safe-worktree-remove --sweep"'
check "prune.md sweep is one plain call per repo" 'printf "%s\n" "$sweep_step" | grep -q "one plain Bash call per repo"'
check "prune.md sweep skips linked worktrees" 'printf "%s\n" "$sweep_step" | grep -q "skip directories that are themselves linked worktrees"'
check "prune.md sweep forbids rm, remove --force, branch -D" 'printf "%s\n" "$sweep_step" | grep -q "Never use .rm., .git worktree remove --force. or .git branch -D."'
check "prune.md --dry-run is an option, not the default" 'printf "%s\n" "$sweep_step" | grep -q -- "--dry-run. is an option when asked, not the default"'
check "prune.md commit step found" '[ -n "$commit_step" ]'
check "prune.md commit step has no && chains" '! printf "%s\n" "$commit_step" | grep -q "&&"'
check "prune.md personal-kb push is plain" 'printf "%s\n" "$commit_step" | grep -q "personal-kb push\`\$"'
check "prune.md commit step has no force or main push" '! printf "%s\n" "$commit_step" | grep -Eq "push.*(--force|-f |origin main|origin HEAD:main)"'
check "prune.md other repos go through gh pr create" 'printf "%s\n" "$commit_step" | grep -q "gh pr create"'
check "prune.md makes the worktree in step 3, before any edit step" '[ "$(line_of "worktree add" "$PRUNE")" -gt "$(line_of "^### 3\." "$PRUNE")" ] && [ "$(line_of "worktree add" "$PRUNE")" -lt "$(line_of "^### 4\." "$PRUNE")" ]'

exit $fail
