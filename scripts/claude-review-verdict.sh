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
     EXECUTION_FACTS_FILE (what claude-review-collect.sh made of the action's execution file),
     REVIEW_JOB_RESULT (result of the model job, default success),
     POLICY_PATH (default .github/review-policy.json), LEDGER_OUT (where ledger.json is written).
     FIRST_MODEL (model id the first pass ran on; the second check needs a different one),
     SECOND_CHECK_WORKFLOW (1 when the calling workflow has the second-check jobs; else none is planned),
     SECOND_OUT_DIR (where plan.json and second-check.out are written, default $RUNNER_TEMP/claude-review).
     second-check.out reads mode=skip unless a second check was handed off; then mode, batches, digest, model.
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
# shellcheck source=/dev/null
. "$CR_LIB_DIR/second-plan.sh"

REVIEW_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
unset GH_TOKEN GITHUB_TOKEN
GH="${GH:-gh}"
: "${REPO:?}" "${PR:?}" "${EXPECTED_SHA:?}" "${BASE_REV:?}" "${POLICY_REV:?}"
EXPECTED_BASE_REF="${EXPECTED_BASE_REF:-}"
STRUCTURED_OUTPUT_FILE="${STRUCTURED_OUTPUT_FILE:-}"
EXECUTION_FACTS_FILE="${EXECUTION_FACTS_FILE:-}"
REVIEW_JOB_RESULT="${REVIEW_JOB_RESULT:-success}"
POLICY_PATH="${POLICY_PATH:-.github/review-policy.json}"
LEDGER_OUT="${LEDGER_OUT:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/claude-review/ledger.json}"
SECOND_OUT_DIR="${SECOND_OUT_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/claude-review}"

ERRORS=""
NOT_RUN=""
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
FILES="[]"
SECOND='{"mode":"skip","reasons":[],"plan":null}'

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

add_not_run() {
  NOT_RUN="${NOT_RUN}$1"$'\n'
  add_error "$1"
}

errors_json() { printf '%s' "$ERRORS" | jq -R -s -c 'split("\n") | map(select(length > 0))'; }

not_run_json() { printf '%s' "$NOT_RUN" | jq -R -s -c 'split("\n") | map(select(length > 0))'; }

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
    add_not_run "review job result: $REVIEW_JOB_RESULT"
  fi
  if [ ! -s "$STRUCTURED_OUTPUT_FILE" ]; then
    add_not_run "review output missing or empty"
    return 0
  fi
  if ! jq -e . "$STRUCTURED_OUTPUT_FILE" > /dev/null 2>&1; then
    add_not_run "review output is not valid JSON"
    return 0
  fi
  problems=$(findings_validate "$STRUCTURED_OUTPUT_FILE")
  if [ -n "$problems" ]; then
    while IFS= read -r line; do
      add_not_run "malformed review output: $line"
    done <<< "$problems"
    return 0
  fi
  SUMMARY=$(jq -r '.summary' "$STRUCTURED_OUTPUT_FILE")
  FINDINGS=$(jq -c '.findings' "$STRUCTURED_OUTPUT_FILE")
}

build_ledger() {
  local scoped outcome
  FILES=$(classify_files "$CHANGED" "$POLICY")
  scoped=$(findings_scope "$FINDINGS" "$RANGES")
  EXEC=$(exec_facts_load "$EXECUTION_FACTS_FILE")
  LEDGER=$(ledger_build "$FILES" "$EXEC" "$scoped" "$(errors_json)" "$POLICY" "$SUMMARY" "$REPO" "$PR" "$EXPECTED_SHA" "$BASE_REV" "$CHANGES")
  LEDGER=$(printf '%s' "$LEDGER" | jq -c -L "$CR_LIB_DIR" --argjson nr "$(not_run_json)" 'include "redact"; .did_not_run = $nr | .review_summary |= redact | .findings |= map(redact_finding)')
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

second_out_write() {
  mkdir -p "$SECOND_OUT_DIR" || return 1
  printf '%s\n' "$1" > "$SECOND_OUT_DIR/second-check.out.tmp" || return 1
  mv "$SECOND_OUT_DIR/second-check.out.tmp" "$SECOND_OUT_DIR/second-check.out"
}

plan_second() {
  local out rc=0
  out=$(second_plan "$LEDGER" "$FILES" "$POLICY" "$CHANGES") || rc=$?
  if ! printf '%s' "$out" | jq -e '.mode | IN("skip", "shadow", "enforce")' > /dev/null 2>&1; then
    out=$(second_plan_error "the planner returned no usable result (exit $rc)")
  fi
  SECOND="$out"
  LEDGER=$(printf '%s' "$LEDGER" | jq -c --argjson s "$SECOND" '
    . + {second: {mode: $s.mode, reasons: $s.reasons, model: ($s.plan.model // null),
                  targets: (($s.plan.targets // []) | length), chunks: (($s.plan.chunks // []) | length)}}')
}

second_mode() { printf '%s' "$SECOND" | jq -r '.mode'; }

publish_second() {
  local model batches digest plan="$SECOND_OUT_DIR/plan.json"
  [ "$(second_mode)" != skip ] || return 0
  model=$(printf '%s' "$SECOND" | jq -r '.plan.model') || return 1
  grep -Eq '^[A-Za-z0-9._-]+$' <<<"$model" || return 1
  mkdir -p "$SECOND_OUT_DIR" || return 1
  printf '%s' "$SECOND" | jq -c '.plan' > "$plan.tmp" || return 1
  mv "$plan.tmp" "$plan" || return 1
  batches=$(jq -c '[.batches[] | {id, max_turns}]' "$plan") || return 1
  digest=$(second_sha256 < "$plan") || return 1
  [ -n "$batches" ] && [ -n "$digest" ] || return 1
  second_out_write "$(printf 'mode=%s\nbatches=%s\ndigest=%s\nmodel=%s' "$(second_mode)" "$batches" "$digest" "$model")"
}

second_handoff_failed() {
  SECOND='{"mode":"skip","reasons":[],"plan":null}'
  second_out_write "mode=skip" || warn "could not reset second-check.out"
  mark_needs_human "$PR_STATE"
  fail "second-check hand-off failed, labelled needs-human"
}

policy_hold_only() {
  printf '%s' "$LEDGER" | jq -e '[.outcome.reasons[].code] | length > 0 and all(. == "t2" or . == "review_config" or . == "human_floor")' > /dev/null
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
  publish_second || second_handoff_failed
  if [ "$(second_mode)" = enforce ]; then
    FINISHED=1
    echo "Handed ${REPO}#${PR} at ${EXPECTED_SHA} to the second check; no label applied"
    return 0
  fi
  mark_needs_human "$PR_STATE"
  if policy_hold_only; then
    FINISHED=1
    echo "Held ${REPO}#${PR} for a human, labelled needs-human: $(printf '%s' "$LEDGER" | jq -r '[.outcome.reasons[].code] | join(", ")')"
    return 0
  fi
  fail "not auto-approved, labelled needs-human: $(printf '%s' "$LEDGER" | jq -r '[.outcome.reasons[].code] | join(", ")')"
}

main() {
  second_out_write "mode=skip"
  load_policy
  load_diff
  load_head
  load_review
  build_ledger
  plan_second
  write_ledger
  post_comment
  apply_labels
}

main
