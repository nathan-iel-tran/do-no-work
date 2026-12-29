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

not() { ! "$@"; }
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

check "old any-finding verdict rule is gone" not grep -qF '(any finding)' "$CARD"
check "old no-findings verdict rule is gone" not grep -qF '(no findings)' "$CARD"
check "severity: high is security, data loss, or a crash or wrong result on input the change will meet" grep -qF 'High: a security issue, data loss, or a crash or wrong result on input the change will meet.' "$CARD"
check "severity: medium is unmet acceptance or spec, or changed behaviour with no test at all" grep -qF 'Medium: the acceptance or a spec requirement unmet, or changed behaviour with no test at all.' "$CARD"
check "severity: low covers weak tests, docs, changelog, spec format and script-checkable gaps" grep -qF 'Low: anything else, including a test that could be stronger, docs, changelog, spec format and other gaps a script can check.' "$CARD"
check "severity: BLOCK only on high or medium" grep -qF 'End with `VERDICT: BLOCK` when any finding is high or medium.' "$CARD"
check "severity: low goes under Notes and Notes-only passes" grep -qF 'Low findings go under `Notes`, one line each, and with only Notes the verdict is `VERDICT: PASS`.' "$CARD"
check "severity: same bar for first, re-review and final-head reviews" grep -qF 'The same bar applies to first, re-review and final-head reviews.' "$CARD"
check "re-review: no longer says any finding blocks a first review" not in_section "## Re-review" "any finding in it still ends"
check "land and review-pass accept only Review scope: full" grep -qF '`land` and `review-pass` accept only `Review scope: full` as the merge verdict, so a delta review never clears a merge.' "$CARD"
check "Re-review section kept" has_line "## Re-review"
check "re-review: delta rule kept" in_section "## Re-review" "check the earlier findings it lists and the delta only"
check "re-review: notes never change the verdict" in_section "## Re-review" "Notes never change the verdict"

exit "$fail"
