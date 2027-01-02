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
front_has() { front | grep -qF -- "$1"; }
in_section() { section "$1" | grep -qF -- "$2"; }

check "frontmatter has omitClaudeMd: true exactly" in_front "omitClaudeMd: true"
check "frontmatter keeps model: opus" in_front "model: opus"
check "frontmatter keeps tools" in_front "tools: Read, Grep, Glob"

keys() { front | awk -F: '/^[A-Za-z]+:/ { print $1 }' | paste -sd' ' -; }
check "frontmatter keys are exactly the known set (no effort key)" [ "$(keys)" = "name description tools model omitClaudeMd hooks" ]
check "frontmatter wires review-handback on SubagentHandback" front_has "matcher: SubagentHandback"
check "frontmatter runs the installed review-handback hook" front_has 'hooks/review-handback.sh'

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
check "land and review-pass accept a full PASS of the head or a chain, never a delta alone" grep -qF 'a delta alone never clears a merge.' "$CARD"
check "delta reports carry a Reviewer model line" grep -qF '`Reviewer model: <your own model id, for example claude-opus-4-8>`' "$CARD"
check "Re-review section kept" has_line "## Re-review"
check "re-review: delta rule kept" in_section "## Re-review" "check the earlier findings it lists and the delta only (the diff since that head)"
check "re-review: Notes never change the verdict" in_section "## Re-review" "Notes never change the verdict"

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
check "full review: nits go under Notes and the verdict follows the severity bar" in_section "## Full review" "nits are low and go under \`Notes\`), so no later round has to discover more; the verdict still follows the severity bar"
check "full review: ends with Nothing else found. before the closing lines" in_section "## Full review" 'end with the line `Nothing else found.` just before the `Review scope`, `Reviewed head` and `VERDICT` lines'
check "nit drop rule is gone" not grep -qF 'Drop style nits' "$CARD"

check "re-review: scope is locked to the prior findings and their fixes" in_section "## Re-review" "scope is locked: with a delta file, check the earlier findings it lists and the delta only (the diff since that head), for whether each earlier finding is fixed and whether the fix introduced a regression; the cases below also block"
check "re-review: a prior verdict file counts as earlier findings" in_section "## Re-review" "a prior verdict file"
check "re-review: a new finding outside the delta blocks only when high or unmet acceptance, the rest is Notes" in_section "## Re-review" 'A new finding outside the delta counts only when it is high (a security issue, data loss, or a crash or wrong result on input the change will meet) or medium because the task'"'"'s acceptance or a spec requirement is left unmet.'
check "re-review: the final-head review reads the whole diff and ends scope full" in_section "## Re-review" 'The review reads the whole diff and still ends `Review scope: full`'
check "re-review: a Prior findings field, none included, locks the scope" in_section "## Re-review" 'has a `Prior findings` field (`none` included), scope is locked'
check "re-review: the final-head review carries every earlier round's findings or none" in_section "## Re-review" 'A final-head review carries a `Prior findings` field (every finding of every earlier round, or `none`) and always a `Last reviewed head: <full sha>` next to it.'
check "re-review: the last reviewed head anchors the untested-new-code rule and the scope stays full, never delta" in_section "## Re-review" 'With no delta file that head is not a delta scope; it is the anchor for the untested-new-code rule: code added after it is new;'
check "re-review: the new-code file marks the new code and is not a delta scope" in_section "## Re-review" 'the prompt also gives `git diff <last reviewed head>..HEAD` as a context file: the lines it adds are the new code, it is not a delta scope, and the verdict still ends `Review scope: full`.'
check "re-review: the lock says the further blocking cases also block" in_section "## Re-review" 'for whether each earlier finding is fixed and whether the fix introduced a regression; the cases below also block'
check "re-review: only a prompt with no head, no findings and no Prior findings field is a first review" in_section "## Re-review" 'Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field is a first review'
check "full review: a Prior findings field makes it not a first review" in_section "## Full review" 'no last reviewed head, earlier findings, prior verdict file or `Prior findings` field in the prompt'
check "report only: a first review lists whatever the Checklist raises, nits included" grep -qF -- '- In a first review, anything the Checklist below raises, nits included.' "$CARD"
check "failure scenario: a Checklist item needs only the Checklist line it breaks" grep -qF -- "except a Checklist item in a first review: its scenario is the Checklist line it breaks, and it is reported and tagged by the severity bar below" "$CARD"
check "closing lines: scope full covers a final-head review and a prompt with no last reviewed head" grep -qF -- '`Review scope: full` (a first review, a prompt with no last reviewed head, or a final-head review)' "$CARD"
check "closing lines: delta scope only when the prompt gives a last reviewed head" grep -qF -- '(only when the prompt gives a delta file and a last reviewed head;' "$CARD"
check "re-review: new code with an error path or new behaviour and no test is medium and blocks" in_section "## Re-review" 'new code in the delta since the last reviewed head that adds an error path or new behaviour with no test covering it is medium and blocks'
check "re-review: no Follow-ups section survives beside Notes" not grep -qF 'Follow-ups' "$CARD"

check "class sweep: a found finding class is Grepped across the repo, outside the diff too, and every instance listed in one finding" grep -qF -- 'Grep the repo for the changed literal or pattern, parallel lists, docs and diagrams outside the diff included, and list every other instance with `file:line` in that one finding, so the builder fixes the class in one round' "$CARD"
check "sticky grades: section exists" has_line "## Sticky grades"
check "sticky grades: every later review gets earlier findings, Notes and the declared Open list" in_section "## Sticky grades" "Every later review on a PR gets all earlier verdicts' findings and Notes and the PR's declared Open list"
check "sticky grades: no re-raising a low item unless its code changed" in_section "## Sticky grades" "do not raise a low item again"
check "sticky grades: a finding of any severity keeps its grade while its code is unchanged" in_section "## Sticky grades" "A finding keeps the grade an earlier review gave it while the code under it is unchanged"
check "sticky grades: no move to a higher grade unless the code changed since that grade" in_section "## Sticky grades" "move any item to a higher grade unless the code under it changed since that grade"
check "sticky grades: the Open list never excuses untested new or changed code" in_section "## Sticky grades" "never excuses new or changed code with no test"
check "sticky grades: a late finding on code an earlier full review read says why it was missed and caps at medium unless a real defect" in_section "## Sticky grades" "must say why an earlier full review missed it, and is at most medium unless it is a real defect (wrong behaviour or a security issue), not a missing test"
check "sticky grades: the final-head review stays full scope with the grades as read-only inputs" in_section "## Sticky grades" "A final-head review stays full scope and gets these grades as read-only inputs"
check "sticky grades: a BLOCK report holds no optional suggestions" in_section "## Sticky grades" "A BLOCK report holds findings only; optional suggestions go under Notes"
check "class sweep: a fix that adds a branch without a test is itself a finding" grep -qF -- 'A fix that adds a branch without a test is itself a finding.' "$CARD"

exit "$fail"
