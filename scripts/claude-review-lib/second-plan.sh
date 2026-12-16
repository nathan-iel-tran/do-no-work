#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

second_sha256() {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

second_tools_root() {
  if [ -n "${CR_TOOLS_ROOT:-}" ]; then
    printf '%s' "$CR_TOOLS_ROOT"
  else
    (cd "$CR_LIB_DIR/../.." && pwd)
  fi
}

second_analyze_block() {
  awk '
    /^  second-analyze:([[:space:]].*)?$/ { on = 1; found = 1; print; next }
    on && (/^  [A-Za-z0-9_-]+:/ || /^[^ [:space:]#]/) { exit }
    on { print }
    END { exit !found }
  ' "$1"
}

second_config_digest() {
  local root="${1:-$(second_tools_root)}" workflow show policy block model
  workflow="$root/.github/workflows/claude-review.yml"
  show="$root/scripts/claude-review-show.sh"
  policy="$root/scripts/claude-review-lib/default-policy.json"
  [ -f "$workflow" ] && [ -f "$show" ] && [ -f "$policy" ] || return 1
  block=$(second_analyze_block "$workflow") || return 1
  model=$(jq -r '.second_check.model | if type == "string" and length > 0 then . else empty end' "$policy") || return 1
  [ -n "$model" ] || return 1
  printf 'job %s\nmodel %s\nshow %s\n' \
    "$(printf '%s\n' "$block" | second_sha256)" \
    "$(printf '%s' "$model" | second_sha256)" \
    "$(second_sha256 < "$show")" | second_sha256
}

second_eval_ok() {
  local root="${1:-$(second_tools_root)}" digest
  digest=$(second_config_digest "$root") || return 1
  jq -e --arg digest "$digest" '
    type == "object"
    and (.config_digest | type) == "string" and .config_digest == $digest
    and (.passed | type) == "number" and (.total | type) == "number"
    and .passed == .total and .total > 0 and .passed == (.passed | floor)' \
    "$root/scripts/claude-review-lib/second-check-eval.json" > /dev/null 2>&1
}

second_plan_error() {
  jq -n -c --arg m "$1" '
    {mode: "skip",
     reasons: [{code: "error", text: ("error: the second check could not be planned: " + ($m | gsub("[\\r\\n\\t]+"; " ") | gsub("`"; "'"'"'")))}],
     plan: null}'
}

second_plan() {
  local dir root digest="" eval_ok=false mode out msg rc=0
  dir=$(mktemp -d) || return 1
  printf '%s' "$1" > "$dir/ledger.json"
  printf '%s' "$2" > "$dir/files.json"
  printf '%s' "$3" > "$dir/policy.json"
  printf '%s' "$4" > "$dir/changes.json"
  root=$(second_tools_root)
  digest=$(second_config_digest "$root" 2> /dev/null) || digest=""
  mode=$(jq -r '.second_check.mode // empty' "$dir/policy.json" 2> /dev/null) || mode=""
  if [ "$mode" = enforce ] && second_eval_ok "$root"; then
    eval_ok=true
  fi
  if out=$(jq -n -c -L "$CR_LIB_DIR" -f "$CR_LIB_DIR/second-plan.jq" \
    --slurpfile ledger "$dir/ledger.json" --slurpfile files "$dir/files.json" \
    --slurpfile policy "$dir/policy.json" --slurpfile changes "$dir/changes.json" \
    --arg first_model "${FIRST_MODEL:-}" --arg workflow "${SECOND_CHECK_WORKFLOW:-}" \
    --arg eval_ok "$eval_ok" --arg digest "$digest" 2> "$dir/err"); then
    printf '%s\n' "$out"
  else
    msg=$(head -n 1 "$dir/err" | cut -c1-200)
    second_plan_error "$msg"
    rc=1
  fi
  rm -rf "$dir"
  return "$rc"
}
