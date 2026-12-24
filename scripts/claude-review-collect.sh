#!/bin/bash
set -euo pipefail
# probe for PR 160, never merged

usage() {
  cat <<'USAGE'
Usage: claude-review-collect.sh <out-dir>
Turns what the model job produced into the two small files the review job downloads: structured-output.json
(the model's findings with token-shaped strings redacted; empty when it is not valid JSON) and
execution-facts.json (which files the model read and which changed lines it was shown, computed here from
the action's execution file). The raw execution log is never kept. <out-dir> is recreated first.
Env: STRUCTURED_OUTPUT, EXECUTION_FILE (optional), WORKSPACE (default GITHUB_WORKSPACE).
USAGE
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
esac

out="${1:?usage: claude-review-collect.sh <out-dir>}"
CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/ledger.sh"

rm -rf "$out"
mkdir "$out"

if printf '%s' "${STRUCTURED_OUTPUT:-}" | jq -e . > /dev/null 2>&1; then
  printf '%s' "$STRUCTURED_OUTPUT" | jq -c -L "$CR_LIB_DIR" 'include "redact"; walk(redact)' > "$out/structured-output.json"
else
  : > "$out/structured-output.json"
fi
exec_log_analyze "${EXECUTION_FILE:-}" "${WORKSPACE:-${GITHUB_WORKSPACE:-}}" > "$out/execution-facts.json"
