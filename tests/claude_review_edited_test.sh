#!/bin/bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WF="$ROOT/.github/workflows/claude-review.yml"
CALLER="$ROOT/.github/workflows/review.yml"
failures=0

ok() {
  if "${@:2}"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}

job_if=$(awk '/^  claude-review:/{on=1; next} on && /^    if:/{print; exit}' "$CALLER")
gate=$(awk '/^  gate:/{on=1; next} on && /^  [a-z][a-z-]*:/{exit} on' "$WF")

ok "the caller still triggers on edited" grep -qE '^    types: \[.*edited.*\]' "$CALLER"
ok "an edited run goes ahead for a base change" grep -q 'github.event.changes.base' <<<"$job_if"
ok "an edited run goes ahead for a body change" grep -q 'github.event.changes.body' <<<"$job_if"
ok "a title-only edit does not run" bash -c '! grep -q "changes.title" <<<"$1"' _ "$job_if"
ok "any non-edit action still runs" grep -q "github.event.action != 'edited'" <<<"$job_if"

ok "the gate reads the title and body live from the API" grep -qE 'gh api "repos/\$REPO/pulls/\$PR"' <<<"$gate"
ok "the gate exposes the live title" grep -q 'title<<' <<<"$gate"
ok "the gate exposes the live body" grep -q 'body<<' <<<"$gate"
ok "the gate uses a random delimiter for the body" grep -q '/dev/urandom' <<<"$gate"
ok "the gate declares the title and body outputs" bash -c 'grep -q "title: \${{ steps.gate.outputs.title }}" <<<"$1" && grep -q "body: \${{ steps.gate.outputs.body }}" <<<"$1"' _ "$gate"
ok "no job reads the body from the event payload" bash -c '! grep -q "github.event.pull_request.body" "$1"' _ "$WF"
ok "no job reads the title from the event payload" bash -c '! grep -q "github.event.pull_request.title" "$1"' _ "$WF"
ok "both save steps read the live body" test "$(grep -c 'PR_BODY: \${{ needs.gate.outputs.body }}' "$WF")" = 2
ok "both save steps read the live title" test "$(grep -c 'PR_TITLE: \${{ needs.gate.outputs.title }}' "$WF")" = 2

ok "the live body and title are used only as env values" bash -c '! grep -E "needs\.gate\.outputs\.(body|title)" "$1" | grep -vE "^ +PR_(BODY|TITLE): \\$\{\{ needs\.gate\.outputs\.(body|title) \}\}$"' _ "$WF"
ok "the gate needs no jq" bash -c '! grep -qE "(^|[^-])jq " <<<"$1"' _ "$gate"

[ "$failures" -eq 0 ] || { echo "$failures FAIL"; exit 1; }
echo "all ok"
