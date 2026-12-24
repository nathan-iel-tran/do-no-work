#!/bin/bash
set -uo pipefail

INPUT=$(cat)
grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }
CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)
printf '%s' "$CMD" | grep_drain -qE '(^|[;&|(`[:space:]])gh[[:space:]]+pr[[:space:]]+create([[:space:]]|$)' || exit 0

OUT=$(printf '%s' "$INPUT" | jq -r '.tool_response | if type == "object" then (.stdout // "") else tostring end' 2>/dev/null)
URL=$(printf '%s\n' "$OUT" | grep -E '^https://github\.com/[^/[:space:]]+/[^/[:space:]]+/pull/[0-9]+$' | tail -n 1)
PR=${URL##*/}
SLUG=${URL#https://github.com/}
SLUG=${SLUG%/pull/*}
[ -n "$PR" ] || exit 0

CWD=$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$CWD" ] && { cd "$CWD" 2>/dev/null || true; }
ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)

local_review() {
  local origin
  origin=$(git -C "$ROOT" remote get-url origin 2>/dev/null) || return 1
  case "$origin" in *github.com[:/]"$SLUG"|*github.com[:/]"$SLUG".git) ;; *) return 1 ;; esac
  grep -qsr 'claude-review' "$ROOT/.github/workflows"
}

remote_review() {
  local ref files f
  ref=$(gh pr view "$PR" -R "$SLUG" --json headRefOid -q .headRefOid 2>/dev/null) || return 2
  files=$(gh api "repos/$SLUG/contents/.github/workflows?ref=$ref" --jq '.[].name' 2>/dev/null) || return 2
  for f in $files; do
    case "$f" in claude-review.yml|claude-review.yaml) return 0 ;; esac
    gh api -H 'Accept: application/vnd.github.raw' "repos/$SLUG/contents/.github/workflows/$f?ref=$ref" 2>/dev/null | grep_drain -q 'claude-review' && return 0
  done
  return 1
}

review_path() {
  local rc
  local_review && return 0
  command -v gh >/dev/null || return 2
  remote_review
  rc=$?
  return "$rc"
}

review_path
case $? in
  0) MSG="A PR was just created. CI claude-review will review it and apply REVIEWED. Wait with: gh pr checks $PR --watch --interval 20. Merge with one literal PR number, gh pr merge $PR --squash --delete-branch, only when REVIEWED is on and all checks are green. Never add REVIEWED yourself to a PR without the needs-human label. A claude-review block is a red check: fix the findings and push. To refresh the review: body changed and the review workflow lists the edited event: the edit alone refreshes it, do not close, reopen or rerun; body changed and edited is not listed: close and reopen the PR (a rerun replays the old body); body unchanged and red only on coverage: gh run rerun <review-run>. A red head gets a fix, never a bare merge of main. If the PR gets the needs-human label, spawn one independent reviewer instead: Only after its VERDICT: PASS on the final head with every check green, save the verdict to a file; in do-no-work, then run review-pass <owner/repo> $PR <head> <verdict-file> to post the independent-review status the gate needs. Then add the label in its own call, gh pr edit $PR --add-label REVIEWED, then merge in a separate call, gh pr merge $PR --squash --match-head-commit <head>. Never merge red, pending or BLOCKed; a push after the review needs a re-review. Implementation agents never label or merge." ;;
  1) MSG="A PR was just created. This repo has no CI review. Spawn one independent reviewer agent on the final head. Only after its VERDICT: PASS on the final head with every check green, save the verdict to a file; in do-no-work, then run review-pass <owner/repo> $PR <head> <verdict-file> to post the independent-review status the gate needs. Then add the label in its own call, gh pr edit $PR --add-label REVIEWED, then merge in a separate call, gh pr merge $PR --squash --match-head-commit <head>. Never merge red, pending or BLOCKed; a push after the review needs a re-review. Implementation agents never label or merge." ;;
  *) MSG="A PR was just created. The review path is unknown: could not read the workflows of $SLUG. Check with: gh pr checks $PR. If claude-review runs, wait for it and never add REVIEWED yourself to a PR without the needs-human label. To refresh its review: body changed and the review workflow lists the edited event: the edit alone refreshes it; body changed and edited is not listed: close and reopen the PR (a rerun replays the old body); body unchanged and red only on coverage: gh run rerun <review-run>. A red head gets a fix, never a bare merge of main. If claude-review does not run: Spawn one independent reviewer agent on the final head. Only after its VERDICT: PASS on the final head with every check green, save the verdict to a file; in do-no-work, then run review-pass <owner/repo> $PR <head> <verdict-file> to post the independent-review status the gate needs. Then add the label in its own call, gh pr edit $PR --add-label REVIEWED, then merge in a separate call, gh pr merge $PR --squash --match-head-commit <head>. Never merge red, pending or BLOCKed; a push after the review needs a re-review. Implementation agents never label or merge." ;;
esac

jq -n --arg m "$MSG" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$m}}'
exit 0
