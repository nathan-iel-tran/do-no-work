#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: claude-review-second-input.sh <batch-id>
Writes the chunk ids of one second-check batch, one per line, to second-check-chunks.txt in INPUT_DIR. The ids are
all the file holds, never a path or other author text. Accepts the plan only when its sha256 equals PLAN_DIGEST (the
review job's second_plan_digest output); on a mismatch, an unknown batch, a malformed id or an existing target file
it exits 1 and writes nothing. Run after claude-review-inputs.sh has recreated INPUT_DIR.
Env: PLAN_FILE, PLAN_DIGEST, INPUT_DIR (default .claude-review-input).
USAGE
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  '')
    usage >&2
    exit 2
    ;;
esac

CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/second-plan.sh"

die() {
  echo "claude-review-second-input: $1" >&2
  exit 1
}

batch="$1"
: "${PLAN_FILE:?}"
INPUT_DIR="${INPUT_DIR:-.claude-review-input}"
target="$INPUT_DIR/second-check-chunks.txt"

[[ "$batch" =~ ^b[0-9]+$ ]] || die "not a batch id: $batch"
[ -n "${PLAN_DIGEST:-}" ] || die "PLAN_DIGEST is empty"
[ -f "$PLAN_FILE" ] || die "plan file not found"
[ "$(second_sha256 < "$PLAN_FILE")" = "$PLAN_DIGEST" ] || die "plan digest does not match the review job's output"
[ -d "$INPUT_DIR" ] || die "$INPUT_DIR does not exist"
{ [ -e "$target" ] || [ -L "$target" ]; } && die "$target already exists"

ids=$(jq -r --arg b "$batch" '
  [.batches[] | select(.id == $b)] as $m
  | if ($m | length) != 1 then error("unknown batch " + $b)
    elif ($m[0].chunks | length) == 0 or any($m[0].chunks[]; (type == "string" and test("^c[0-9]+$")) | not)
    then error("malformed chunk ids in batch " + $b)
    else $m[0].chunks[] end' "$PLAN_FILE") || die "batch $batch is not usable in the plan"

printf '%s\n' "$ids" > "$target"
