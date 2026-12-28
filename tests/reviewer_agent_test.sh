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

check "verdict line PASS kept" grep -qF '`VERDICT: PASS` (no findings)' "$CARD"
check "verdict line BLOCK kept" grep -qF '`VERDICT: BLOCK` (any finding)' "$CARD"
check "land and review-pass accept only Review scope: full" grep -qF '`land` and `review-pass` accept only `Review scope: full` as the merge verdict, so a delta review never clears a merge.' "$CARD"
check "Re-review section kept" has_line "## Re-review"
check "re-review: delta rule kept" in_section "## Re-review" "check the earlier findings it lists and the delta only"
check "re-review: follow-ups never change the verdict" in_section "## Re-review" "Follow-ups never change the verdict"

check "has a ## Checklist section" has_line "## Checklist"
check "checklist: every new branch or error path has a test that fails without it" in_section "## Checklist" "every new branch or error path has a test that fails without it"
check "checklist: spec deltas name the older requirement they replace or contradict" in_section "## Checklist" "spec deltas name any older requirement they replace or contradict (MODIFIED or REMOVED, or \"SHALL replace\")"
check "checklist: docs, changelog fragment, README and TODO match the code" in_section "## Checklist" "docs, the CHANGELOG or fragment, README and TODO match the code"
check "checklist: edge inputs" in_section "## Checklist" "edge inputs (empty, non-ASCII or quoted paths, NaN or negative numbers, non-numeric env values) are handled or rejected"
check "checklist: same bug class at every call site" in_section "## Checklist" "the same bug class is checked at every call site, not only the one shown"
check "checklist: no swallowed errors" in_section "## Checklist" "no swallowed errors"
check "checklist: no narration comments" in_section "## Checklist" "no narration comments"

check "has a ## Full review section" has_line "## Full review"
check "full review: works through the checklist and reports every finding in one pass, nits included" in_section "## Full review" "work through the Checklist and report every finding in one pass, nits included"
check "full review: any finding blocks" in_section "## Full review" "Any finding, a nit too, ends BLOCK"
check "full review: ends with Nothing else found. before the closing lines" in_section "## Full review" 'end with the line `Nothing else found.` just before the `Review scope`, `Reviewed head` and `VERDICT` lines'
check "nit drop rule is gone" not grep -qF 'Drop style nits' "$CARD"

check "re-review: scope is locked to the prior findings and their fixes" in_section "## Re-review" "scope is locked: check the earlier findings it lists and the delta only, and only for (a) whether each earlier finding is fixed and (b) whether the fix introduced a regression"
check "re-review: a prior verdict file counts as earlier findings" in_section "## Re-review" "a prior verdict file"
check "re-review: a new non-bug goes under Follow-ups (non-blocking)" in_section "## Re-review" 'not a real bug (wrong behaviour, security, data loss, or the task'"'"'s acceptance or a spec requirement left unmet) goes under `Follow-ups (non-blocking)`'
check "re-review: a real bug blocks wherever it is" in_section "## Re-review" "A real bug blocks wherever it is"
check "re-review: the final-head review keeps the lock against Prior findings" in_section "## Re-review" 'It keeps the same lock: it reads the whole diff, blocks only on an unfixed prior finding, a regression, a real bug or untested new code in the delta since the last reviewed head, and ends `Review scope: full`'
check "re-review: a Prior findings field, none included, locks the scope" in_section "## Re-review" 'has a `Prior findings` field (`none` included), scope is locked'
check "re-review: the final-head review carries every earlier round's findings or none" in_section "## Re-review" 'A final-head review carries a `Prior findings` field: every finding of every earlier round, or `none`.'
check "re-review: only a prompt with no head, no findings and no Prior findings field is a first review" in_section "## Re-review" 'Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field is a first review'
check "full review: a Prior findings field makes it not a first review" in_section "## Full review" 'no last reviewed head, earlier findings or `Prior findings` field in the prompt'
check "report only: a full review lists whatever the Checklist raises, nits included" grep -qF -- '- In a full review, anything the Checklist below raises, nits included.' "$CARD"
check "failure scenario: a Checklist item needs only the Checklist line it breaks" grep -qF -- "except a Checklist item in a full review: its scenario is the Checklist line it breaks, and it is reported and blocks" "$CARD"
check "closing lines: scope full covers a final-head review and a prompt with no last reviewed head" grep -qF -- '`Review scope: full` (a first review, a prompt with no last reviewed head, or a final-head review)' "$CARD"
check "closing lines: delta scope only when the prompt gives a last reviewed head" grep -qF -- '(only when the prompt gives a last reviewed head)' "$CARD"
check "re-review: new code with an error path or new behaviour and no test blocks like a real bug" in_section "## Re-review" 'New code in the delta since the last reviewed head that adds a new error path or new behaviour with no test covering it blocks the same as a real bug'
check "re-review: a nit about untested new code stays a follow-up" in_section "## Re-review" 'a nit about it stays a follow-up'
check "re-review: no line says the lock blocks only on prior, regression or real bug without the test rule" not grep -qF 'a regression or a real bug, and ends' "$CARD"
check "re-review: the old Notes list is gone" not grep -qF 'under `Notes`' "$CARD"

exit "$fail"
