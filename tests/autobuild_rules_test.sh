#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILL="$REPO/claude/skills/autobuild/SKILL.md"
fail=0
has() {
  if tr '\n' ' ' < "$SKILL" | tr -s ' ' | grep -qF -- "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi
}
lacks() {
  if tr '\n' ' ' < "$SKILL" | tr -s ' ' | grep -qF -- "$2"; then echo "FAIL $1"; fail=1; else echo "ok   $1"; fi
}

has "one push per round" "batch the round's fixes and the Proof update into one push"
has "no push while own checks run" "Don't push while your own checks are still running unless the head you would replace is already known red"
has "a red head gets a fix, never a bare merge of main" "never a bare merge of main"
has "main merged only when green or the merge is the fix" "Merge origin/main in only when main moved and the head is green or the merge is itself the fix"
has "edited listed: nothing more" "the edit alone reruns it, so never close, reopen or rerun"
has "edited not listed: close and reopen" "Body changed and \`edited\` is not listed: close and reopen the PR"
has "a rerun replays the old body" "a rerun replays the old payload and reads the old body"
has "coverage-only red reruns the run" "red only on coverage: \`gh run rerun <review-run>\`"
lacks "rerun is not --failed" "gh run rerun <review-run> --failed"

exit $fail
