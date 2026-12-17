#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: claude-review-second-check.sh
Decide the second check in code. Verifies the plan digest, merges every batch's findings and execution facts,
builds a ledger over the plan's targets and computes the outcome; the model never decides. Shadow mode posts a
"would decide" comment and changes no label. Enforce mode applies REVIEWED (after the approval DM) or needs-human.
Exit 0 when the shadow comment was posted or REVIEWED was applied; exit 1 otherwise. Fails closed.
Run in a checkout of the PR head (fetch-depth 0) with the base and default branches fetched.
Env: SECOND_MODE (the review job's second_check output; anything but enforce means no label is ever touched),
     REPO, PR, EXPECTED_SHA, BASE_REV, POLICY_REV, EXPECTED_BASE_REF, PLAN_FILE, PLAN_DIGEST, BATCH_DIR
     (one directory per batch, claude-review-second-batch-<sha>-<batch id>), SECOND_JOB_RESULT, LEDGER_OUT,
     AUDIT_OUT, RUN_URL, GH_TOKEN, optional DISCORD_BOT_TOKEN and DISCORD_OWNER_ID (both needed to send the DM),
     NOTIFY (default .claude-review-tools/claude/hooks/claude-notify.sh),
     COMMENT_AUTHOR (login of the token's own comments, default github-actions[bot]), POLICY_PATH, GH (tests).
USAGE
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
esac

CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/policy.sh"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/second.sh"

REVIEW_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
DM_BOT="${DISCORD_BOT_TOKEN:-}"
DM_OWNER="${DISCORD_OWNER_ID:-}"
unset GH_TOKEN GITHUB_TOKEN DISCORD_BOT_TOKEN DISCORD_OWNER_ID
GH="${GH:-gh}"
NOTIFY="${NOTIFY:-.claude-review-tools/claude/hooks/claude-notify.sh}"
: "${REPO:?}" "${PR:?}" "${EXPECTED_SHA:?}" "${BASE_REV:?}" "${POLICY_REV:?}" "${PLAN_FILE:?}" "${PLAN_DIGEST:?}" "${BATCH_DIR:?}"
EXPECTED_BASE_REF="${EXPECTED_BASE_REF:-}"
SECOND_JOB_RESULT="${SECOND_JOB_RESULT:-}"
POLICY_PATH="${POLICY_PATH:-.github/review-policy.json}"
OUT_DIR="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/claude-review"
LEDGER_OUT="${LEDGER_OUT:-$OUT_DIR/second-ledger.json}"
AUDIT_OUT="${AUDIT_OUT:-$OUT_DIR/audit.jsonl}"
RUN_URL="${RUN_URL:-}"
COMMENT_AUTHOR="${COMMENT_AUTHOR:-github-actions[bot]}"

ERRORS=""
FINISHED=""
MODE=shadow
if [ "${SECOND_MODE:-}" = enforce ]; then
  MODE=enforce
fi
POLICY=""
CHANGED="[]"
RANGES="{}"
CHANGES="{}"
LEDGER=""
PR_STATE=""
HEAD_PROBLEM=""
COMMENT_ID=""
AUDIT_READY=false
if [ "$MODE" = enforce ] && [ -n "$DM_BOT" ] && [ -n "$DM_OWNER" ]; then
  AUDIT_READY=true
fi
WORK=$(mktemp -d)

fail() {
  FINISHED=1
  echo "::error::$1"
  exit 1
}

warn() { echo "::warning::$1"; }

clip() { printf '%s' "$1" | tr '\n' ' ' | cut -c1-300; }

gh_call() {
  if [ -n "$REVIEW_TOKEN" ]; then
    GH_TOKEN="$REVIEW_TOKEN" "$GH" "$@"
  else
    "$GH" "$@"
  fi
}

add_error() { ERRORS="${ERRORS}$1"$'\n'; }

errors_json() { printf '%s' "$ERRORS" | jq -R -s -c 'split("\n") | map(select(length > 0))'; }

ensure_needs_human_label() {
  local names
  names=$(gh_call label list -R "$REPO" --limit 500 --json name)
  if printf '%s' "$names" | jq -e 'map(.name) | index("needs-human")' > /dev/null; then
    return 0
  fi
  gh_call label create needs-human -R "$REPO" --color D93F0B \
    --description "Not auto-approved by the review policy: a human decides"
}

mark_needs_human() {
  local state
  state=$(gh_call pr view "$PR" -R "$REPO" --json labels)
  if printf '%s' "$state" | jq -e '.labels | map(.name) | index("REVIEWED")' > /dev/null; then
    gh_call pr edit "$PR" -R "$REPO" --remove-label REVIEWED
  fi
  ensure_needs_human_label
  gh_call pr edit "$PR" -R "$REPO" --add-label needs-human
}

on_exit() {
  local rc=$?
  rm -rf "$WORK"
  if [ "$rc" -eq 0 ] || [ -n "$FINISHED" ]; then
    return 0
  fi
  FINISHED=1
  echo "::error::claude-review second check failed unexpectedly (exit $rc)"
  printf "## Claude review: second check\n\n**Outcome: needs-human**\n\nThe second check failed unexpectedly (exit %s), so nothing was auto-approved.\n\nReviewed commit: \`%s\`\n" \
    "$rc" "$EXPECTED_SHA" | put_comment || warn "could not post the failure comment"
  if [ "$MODE" = enforce ]; then
    mark_needs_human || warn "could not apply needs-human"
  fi
  exit 1
}
trap on_exit EXIT

load_plan() {
  local out
  cp "$PLAN_FILE" "$WORK/plan.raw" 2> /dev/null || {
    add_error "plan file unreadable"
    second_empty_plan "$MODE" > "$WORK/plan.json"
    return 0
  }
  if [ "$(second_sha256 < "$WORK/plan.raw")" != "$PLAN_DIGEST" ]; then
    add_error "plan digest does not match the review job's output"
    second_empty_plan "$MODE" > "$WORK/plan.json"
    return 0
  fi
  if ! out=$(second_plan_check "$WORK/plan.raw" "$EXPECTED_SHA"); then
    add_error "plan unusable: $(clip "$out")"
    second_empty_plan "$MODE" > "$WORK/plan.json"
    return 0
  fi
  printf '%s' "$out" > "$WORK/plan.json"
  if [ "$(jq -r '.mode' "$WORK/plan.json")" != "$MODE" ]; then
    add_error "plan mode differs from the review job's second_check output"
  fi
}

load_policy() {
  local out
  if out=$(policy_load "$POLICY_REV" "$POLICY_PATH"); then
    POLICY="$out"
    return 0
  fi
  add_error "policy unreadable: $(clip "$out")"
  POLICY=$(policy_defaults)
}

load_diff() {
  local out
  if ! out=$(diff_changes_json "$BASE_REV" "$EXPECTED_SHA" 2>&1); then
    add_error "diff content unreadable: $(clip "$out")"
    return 0
  fi
  CHANGES="$out"
  if ! out=$(changed_files_json "$BASE_REV" "$EXPECTED_SHA" "$CHANGES" 2>&1); then
    add_error "changed files unreadable: $(clip "$out")"
    return 0
  fi
  CHANGED="$out"
  if ! out=$(diff_ranges_json "$BASE_REV" "$EXPECTED_SHA" 2>&1); then
    add_error "diff hunks unreadable: $(clip "$out")"
    return 0
  fi
  RANGES="$out"
}

check_head() {
  local head base
  HEAD_PROBLEM=""
  if ! PR_STATE=$(gh_call pr view "$PR" -R "$REPO" --json headRefOid,baseRefName,labels); then
    HEAD_PROBLEM="could not read the PR head SHA"
    return 0
  fi
  head=$(printf '%s' "$PR_STATE" | jq -r '.headRefOid')
  base=$(printf '%s' "$PR_STATE" | jq -r '.baseRefName')
  if [ "$head" != "$EXPECTED_SHA" ]; then
    HEAD_PROBLEM="PR head moved (${EXPECTED_SHA} -> ${head})"
  elif [ -n "$EXPECTED_BASE_REF" ] && [ "$base" != "$EXPECTED_BASE_REF" ]; then
    HEAD_PROBLEM="PR base changed (${EXPECTED_BASE_REF} -> ${base})"
  fi
}

load_head() {
  check_head
  if [ -n "$HEAD_PROBLEM" ]; then
    add_error "$HEAD_PROBLEM; labels untouched"
  fi
}

load_facts() {
  local line
  if [ "$SECOND_JOB_RESULT" != success ]; then
    add_error "second-analyze job result: ${SECOND_JOB_RESULT:-unknown}"
  fi
  second_merge_facts "$WORK/plan.json" "$BATCH_DIR" > "$WORK/facts.json"
  second_merge_findings "$WORK/plan.json" "$BATCH_DIR" > "$WORK/findings.json"
  while IFS= read -r line; do
    add_error "$line"
  done < <(jq -r '.problems[]' "$WORK/findings.json")
}

build_ledger() {
  local files targets scoped summary
  if files=$(classify_files "$CHANGED" "$POLICY"); then
    printf '%s' "$files" > "$WORK/files.json"
  else
    add_error "changed files could not be classified"
    echo '[]' > "$WORK/files.json"
  fi
  second_floor_paths "$WORK/files.json" > "$WORK/floor.json"
  if ! targets=$(second_target_files "$WORK/plan.json" "$WORK/files.json" 2>&1); then
    add_error "plan targets unusable: $(clip "$targets")"
    targets='[]'
  fi
  scoped=$(findings_scope "$(jq -c '.findings' "$WORK/findings.json")" "$RANGES")
  summary=$(jq -r '.summary' "$WORK/findings.json")
  LEDGER=$(ledger_build "$targets" "$(cat "$WORK/facts.json")" "$scoped" "$(errors_json)" "$POLICY" "$summary" "$REPO" "$PR" "$EXPECTED_SHA" "$BASE_REV" "$CHANGES")
  LEDGER=$(printf '%s' "$LEDGER" | jq -c -L "$CR_LIB_DIR" 'include "redact"; .review_summary |= redact | .findings |= map(redact_finding)')
  LEDGER=$(printf '%s' "$LEDGER" | second_ledger_extend "$WORK/plan.json" "$WORK/floor.json" "$AUDIT_READY" "$PLAN_DIGEST")
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --argjson outcome "$(printf '%s' "$LEDGER" | second_outcome)" '. + {outcome: $outcome}')
}

set_reason() {
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --arg c "$1" --arg t "$2" \
    '.outcome.reasons += [{code: $c, text: $t}] | .outcome.decision = "needs-human"')
}

init_dm() {
  if { [ -z "$DM_BOT" ] || [ -z "$DM_OWNER" ]; } && { [ "$MODE" = enforce ] || [ "$(decision)" = REVIEWED ]; }; then
    set_dm not_configured
  fi
}

set_dm() {
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --arg dm "$1" '.second_check.dm = $dm')
}

decision() { printf '%s' "$LEDGER" | jq -r '.outcome.decision'; }

write_ledger() {
  mkdir -p "$(dirname "$LEDGER_OUT")"
  printf '%s\n' "$LEDGER" > "$LEDGER_OUT"
}

write_audit() {
  mkdir -p "$(dirname "$AUDIT_OUT")"
  printf '%s' "$LEDGER" | second_audit_line "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$RUN_URL" >> "$AUDIT_OUT"
}

write_summary() {
  local fence='```'
  [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 0
  {
    printf '%s' "$LEDGER" | second_render summary
    printf '\n\n%sjson\n%s\n%s\n' "$fence" "$(tail -n 1 "$AUDIT_OUT")" "$fence"
  } >> "$GITHUB_STEP_SUMMARY"
}

put_comment() {
  if [ -n "$COMMENT_ID" ]; then
    jq -Rs '{body: .}' | gh_call api "repos/$REPO/issues/comments/$COMMENT_ID" -X PATCH --input - > /dev/null
  else
    gh_call pr comment "$PR" -R "$REPO" --body-file - > /dev/null
  fi
}

publish() {
  printf '%s' "$LEDGER" | second_render comment | put_comment
}

find_pending_comment() {
  local marker="claude-review-second sha=$EXPECTED_SHA mode=$MODE outcome=pending"
  local plain='^[][A-Za-z0-9._-]+$'
  [[ "$COMMENT_AUTHOR" =~ $plain ]] || return 1
  gh_call api "repos/$REPO/issues/$PR/comments" --paginate \
    --jq ".[] | select(.user.login == \"$COMMENT_AUTHOR\" and (.body | contains(\"$marker\"))) | .id" | tail -n 1
}

post_pending() {
  local url id
  url=$(printf '%s' "$LEDGER" | second_render pending | gh_call pr comment "$PR" -R "$REPO" --body-file -) || return 1
  id="${url##*issuecomment-}"
  if ! [[ "$id" =~ ^[0-9]+$ ]]; then
    id=$(find_pending_comment) || return 1
  fi
  [[ "$id" =~ ^[0-9]+$ ]] || return 1
  COMMENT_ID="$id"
}

send_dm() {
  local text
  if [ -z "$DM_BOT" ] || [ -z "$DM_OWNER" ]; then
    set_dm not_configured
    return 1
  fi
  text=$(printf '%s' "$LEDGER" | second_dm_text "$RUN_URL")
  if second_send_dm "$text"; then
    set_dm sent
    return 0
  fi
  set_dm failed
  return 1
}

record() {
  write_ledger
  write_audit
  write_summary
}

finish_shadow() {
  if [ "$(decision)" = REVIEWED ]; then
    send_dm || true
  fi
  record
  if ! publish; then
    fail "could not post the shadow comment"
  fi
  FINISHED=1
  echo "Second check (shadow) for ${REPO}#${PR} at ${EXPECTED_SHA}: would decide $(decision)"
}

label_needs_human_and_fail() {
  mark_needs_human
  fail "not auto-approved, labelled needs-human: $(printf '%s' "$LEDGER" | jq -r '[.outcome.reasons[].code] | join(", ")')"
}

finish_needs_human() {
  record
  publish || warn "could not post the second-check comment"
  label_needs_human_and_fail
}

finish_head_moved() {
  set_reason error "$HEAD_PROBLEM; labels untouched"
  record
  publish || warn "could not post the second-check comment"
  fail "$HEAD_PROBLEM; labels untouched"
}

set_note() {
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --arg n "$1" '.second_check.note = $n')
}

rollback_labels() {
  local rc=0
  gh_call pr edit "$PR" -R "$REPO" --remove-label REVIEWED || rc=1
  { ensure_needs_human_label && gh_call pr edit "$PR" -R "$REPO" --add-label needs-human; } || warn "could not apply needs-human"
  return "$rc"
}

notify_rollback_failed() {
  if [ -z "$DM_BOT" ] || [ -z "$DM_OWNER" ]; then
    warn "no DM secrets to report the failed rollback"
    return 0
  fi
  second_send_dm "ROLLBACK FAILED on ${REPO}#${PR}: remove REVIEWED by hand" || warn "could not DM the failed rollback"
}

rollback() {
  set_reason "$1" "$2"
  case "$(printf '%s' "$LEDGER" | jq -r '.second_check.dm')" in
    pending | pending-send) set_dm not_needed ;;
  esac
  record
  if ! rollback_labels; then
    set_reason error "the rollback failed: REVIEWED may remain on the PR, remove it by hand"
    set_note "rollback_failed: REVIEWED may remain"
    record
    notify_rollback_failed
  fi
  publish || warn "could not update the second-check comment"
  fail "rolled back to needs-human: $(printf '%s' "$LEDGER" | jq -r '[.outcome.reasons[].code] | join(", ")')"
}

apply_reviewed() {
  if printf '%s' "$PR_STATE" | jq -e '.labels | map(.name) | index("needs-human")' > /dev/null; then
    gh_call pr edit "$PR" -R "$REPO" --remove-label needs-human
  fi
  gh_call pr edit "$PR" -R "$REPO" --add-label REVIEWED
}

approve() {
  if ! post_pending; then
    set_reason error "the pending comment could not be posted"
    finish_needs_human
  fi
  check_head
  if [ -n "$HEAD_PROBLEM" ]; then
    finish_head_moved
  fi
  set_dm pending
  record
  apply_reviewed
  check_head
  if [ -n "$HEAD_PROBLEM" ]; then
    rollback error "$HEAD_PROBLEM after REVIEWED was applied; the label was rolled back"
  fi
  publish || rollback error "the final comment could not be written; the label was rolled back"
  set_dm pending-send
  record
  send_dm || rollback audit_unavailable "the approval DM could not be sent; the label was rolled back"
  record
  FINISHED=1
  echo "Applied REVIEWED to ${REPO}#${PR} at ${EXPECTED_SHA} (second check)"
}

finish_enforce() {
  check_head
  if [ -n "$HEAD_PROBLEM" ]; then
    finish_head_moved
  fi
  if [ "$(decision)" = REVIEWED ]; then
    approve
    return 0
  fi
  finish_needs_human
}

main() {
  load_policy
  load_plan
  load_diff
  load_head
  load_facts
  build_ledger
  init_dm
  if [ "$MODE" = shadow ]; then
    finish_shadow
    return 0
  fi
  finish_enforce
}

main
