#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CARD="$REPO/claude/agents/reviewer.md"
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
}

front() { awk 'NR==1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$CARD"; }
section() { awk -v h="$1" '$0 == h { on = 1; next } /^## / { on = 0 } on' "$CARD"; }
has_line() { grep -qxF -- "$1" "$CARD"; }
in_front() { front | grep -qxF -- "$1"; }
in_section() { section "$1" | grep -qF -- "$2"; }

check "frontmatter has omitClaudeMd: true exactly" in_front "omitClaudeMd: true"
check "frontmatter keeps model: opus" in_front "model: opus"
check "frontmatter keeps tools" in_front "tools: Read, Grep, Glob"

keys() { front | awk -F: '/^[A-Za-z]+:/ { print $1 }' | paste -sd' ' -; }
check "frontmatter keys are exactly the known set (no effort key)" [ "$(keys)" = "name description tools model omitClaudeMd" ]

check "the card says it must Read the repo CLAUDE.md itself" grep -q "you must Read it yourself, because no CLAUDE.md is loaded for you" "$CARD"

check "has a ## Reading section" has_line "## Reading"
check "reading: diff file once, in full" in_section "## Reading" "Read the diff file once, in full."
check "reading: big files by Grep then offset and limit" in_section "## Reading" 'any other file over 400 lines, Grep for the symbol and Read with `offset` and `limit`; never Read the whole file'
check "reading: never CHANGELOG, lockfile or generated" in_section "## Reading" 'Never read `CHANGELOG.md`, a lockfile or a generated file.'
check "reading: repo CLAUDE.md once" in_section "## Reading" 'Read the repo `CLAUDE.md` once.'

check "verdict line PASS kept" grep -qF '`VERDICT: PASS` (no findings)' "$CARD"
check "verdict line BLOCK kept" grep -qF '`VERDICT: BLOCK` (any finding)' "$CARD"
check "land and review-pass accept only Review scope: full" grep -qF '`land` and `review-pass` accept only `Review scope: full` as the merge verdict, so a delta review never clears a merge.' "$CARD"
check "Re-review section kept" has_line "## Re-review"
check "re-review: delta rule kept" in_section "## Re-review" "check the earlier findings it lists and the delta only"
check "re-review: notes never change the verdict" in_section "## Re-review" "Notes never change the verdict"

exit "$fail"
