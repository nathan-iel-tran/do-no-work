#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

for s in install.sh scripts/changelog.sh scripts/public-safety-check.sh scripts/comment-check.sh scripts/install-manifest.sh \
  scripts/claude-review-verdict.sh scripts/claude-review-inputs.sh scripts/claude-review-show.sh scripts/claude-review-collect.sh scripts/claude-review-second-input.sh scripts/claude-review-second-check.sh scripts/review-eval/review-eval tests/run-all.sh \
  claude/skills/tighten/scripts/preflight.sh claude/skills/tighten/scripts/sync-check.sh \
  bin/team-dispatch bin/team-librarian bin/team-miner bin/team-security bin/team-status bin/team-schedule bin/dnw-verify bin/team-knowledge bin/dnw-drive bin/safe-worktree-remove; do
  out="$(cd "$REPO" && bash "$s" --help 2>&1)" && rc=0 || rc=$?
  check "$s --help exits 0" "[ $rc -eq 0 ]"
  check "$s --help prints usage" "printf '%s' \"\$out\" | grep -qi 'usage\|^[A-Za-z].*\\.\$'"
done

out="$(bash "$REPO/claude/skills/tighten/scripts/tier.sh" --help 2>&1)" && rc=0 || rc=$?
check "tier.sh --help exits 2 with usage" "[ $rc -eq 2 ] && printf '%s' \"\$out\" | grep -q 'usage: tier.sh'"

out="$(bash "$REPO/scripts/changelog.sh" 2>&1)" && rc=0 || rc=$?
check "changelog.sh with no argument exits 2 with usage" "[ $rc -eq 2 ] && printf '%s' \"\$out\" | grep -q 'Usage: scripts/changelog.sh next'"

exit "$fail"
