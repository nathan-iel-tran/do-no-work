#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Compute the review outcome in code and apply REVIEWED or needs-human. The model returns findings only:
no model output by itself produces REVIEWED. Fails closed. Exit 0 only when REVIEWED was applied.
Run in a checkout of the PR head (fetch-depth 0) with the base and default branches fetched.
GH_TOKEN is read once and handed only to gh, never to git.
Env: REPO (owner/name), PR (number), EXPECTED_SHA (head commit the job started on),
     BASE_REV (base revision to diff against, e.g. origin/main),
     POLICY_REV (revision to read the policy from: the repository's default branch, never the PR's own),
     EXPECTED_BASE_REF (base branch name the job started on; a PR retargeted since is not approved),
     STRUCTURED_OUTPUT_FILE (JSON from the action: {summary, findings[]}),
     EXECUTION_FILE (the action's execution file), LOG_WORKSPACE (workspace path inside that log),
     REVIEW_JOB_RESULT (result of the model job, default success),
     POLICY_PATH (default .github/review-policy.json), LEDGER_OUT (where ledger.json is written).
     GH overrides the gh binary (tests).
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
. "$CR_LIB_DIR/ledger.sh"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/findings.sh"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/outcome.sh"

REVIEW_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
unset GH_TOKEN GITHUB_TOKEN
GH="${GH:-gh}"
: "${REPO:?}" "${PR:?}" "${EXPECTED_SHA:?}" "${BASE_REV:?}" "${POLICY_REV:?}"
EXPECTED_BASE_REF="${EXPECTED_BASE_REF:-}"
STRUCTURED_OUTPUT_FILE="${STRUCTURED_OUTPUT_FILE:-}"
EXECUTION_FILE="${EXECUTION_FILE:-}"
LOG_WORKSPACE="${LOG_WORKSPACE:-}"
REVIEW_JOB_RESULT="${REVIEW_JOB_RESULT:-success}"
POLICY_PATH="${POLICY_PATH:-.github/review-policy.json}"
LEDGER_OUT="${LEDGER_OUT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/claude-review/ledger.json}"

ERRORS=""
FINISHED=""
POLICY=""
CHANGED="[]"
RANGES="{}"
CHANGES="{}"
SUMMARY=""
FINDINGS="[]"
EXEC=""
LEDGER=""
PR_STATE=""
HEAD_PROBLEM=""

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

on_exit() {
  local rc=$?
  if [ "$rc" -eq 0 ] || [ -n "$FINISHED" ]; then
    return 0
  fi
  FINISHED=1
  echo "::error::claude-review failed unexpectedly (exit $rc); marking needs-human"
  printf "## Claude review\n\n**Outcome: needs-human**\n\nThe review script failed unexpectedly (exit %s), so nothing was auto-approved.\n\nReviewed commit: \`%s\`\n" \
    "$rc" "$EXPECTED_SHA" | gh_call pr comment "$PR" -R "$REPO" --body-file - || warn "could not post the failure comment"
  { ensure_needs_human_label && gh_call pr edit "$PR" -R "$REPO" --add-label needs-human; } || warn "could not apply needs-human"
  exit 1
}
trap on_exit EXIT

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

load_review() {
  local problems line
  if [ "$REVIEW_JOB_RESULT" != success ]; then
    add_error "review job result: $REVIEW_JOB_RESULT"
  fi
  if [ ! -s "$STRUCTURED_OUTPUT_FILE" ]; then
    add_error "review output missing or empty"
    return 0
  fi
  if ! jq -e . "$STRUCTURED_OUTPUT_FILE" > /dev/null 2>&1; then
    add_error "review output is not valid JSON"
    return 0
  fi
  problems=$(findings_validate "$STRUCTURED_OUTPUT_FILE")
  if [ -n "$problems" ]; then
    while IFS= read -r line; do
      add_error "malformed review output: $line"
    done <<< "$problems"
    return 0
  fi
  SUMMARY=$(jq -r '.summary' "$STRUCTURED_OUTPUT_FILE")
  FINDINGS=$(jq -c '.findings' "$STRUCTURED_OUTPUT_FILE")
}

build_ledger() {
  local files scoped outcome
  files=$(classify_files "$CHANGED" "$POLICY")
  scoped=$(findings_scope "$FINDINGS" "$RANGES")
  EXEC=$(exec_log_analyze "$EXECUTION_FILE" "$LOG_WORKSPACE")
  LEDGER=$(ledger_build "$files" "$EXEC" "$scoped" "$(errors_json)" "$POLICY" "$SUMMARY" "$REPO" "$PR" "$EXPECTED_SHA" "$BASE_REV" "$CHANGES")
  LEDGER=$(printf '%s' "$LEDGER" | jq -c -L "$CR_LIB_DIR" 'include "redact"; .review_summary |= redact | .findings |= map(redact_finding)')
  outcome=$(printf '%s' "$LEDGER" | outcome_compute)
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --argjson outcome "$outcome" '. + {outcome: $outcome}')
}

write_ledger() {
  mkdir -p "$(dirname "$LEDGER_OUT")"
  printf '%s\n' "$LEDGER" > "$LEDGER_OUT"
}

post_comment() {
  local body
  body=$(printf '%s' "$LEDGER" | render_comment)
  printf '%s' "$body" | gh_call pr comment "$PR" -R "$REPO" --body-file - || warn "could not post the review comment"
}

mark_needs_human() {
  if printf '%s' "$1" | jq -e '.labels | map(.name) | index("REVIEWED")' > /dev/null; then
    gh_call pr edit "$PR" -R "$REPO" --remove-label REVIEWED
  fi
  ensure_needs_human_label
  gh_call pr edit "$PR" -R "$REPO" --add-label needs-human
}

apply_labels() {
  local decision
  decision=$(printf '%s' "$LEDGER" | jq -r '.outcome.decision')
  check_head
  if [ -n "$HEAD_PROBLEM" ]; then
    fail "$HEAD_PROBLEM; labels untouched"
  fi
  if [ "$decision" = REVIEWED ]; then
    gh_call pr edit "$PR" -R "$REPO" --add-label REVIEWED
    FINISHED=1
    echo "Applied REVIEWED to ${REPO}#${PR} at ${EXPECTED_SHA}"
    return 0
  fi
  mark_needs_human "$PR_STATE"
  fail "not auto-approved, labelled needs-human: $(printf '%s' "$LEDGER" | jq -r '[.outcome.reasons[].code] | join(", ")')"
}

main() {
  load_policy
  load_diff
  load_head
  load_review
  build_ledger
  write_ledger
  post_comment
  apply_labels
}

main
