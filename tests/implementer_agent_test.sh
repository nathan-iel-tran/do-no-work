#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CARD="$REPO/claude/agents/implementer.md"
REVIEWER="$REPO/claude/agents/reviewer.md"
SKILL="$REPO/claude/skills/autobuild/SKILL.md"
SKILLS_DOC="$REPO/docs/skills.md"
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
}

not() { ! "$@"; }
eq() { [ "$1" = "$2" ] || { echo "  got: $1" >&2; return 1; }; }

front() { awk 'NR==1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$1"; }
body() { awk 'NR==1 { if ($0 != "---") exit; next } !done && $0 == "---" { done = 1; next } done { print }' "$1"; }
key() { front "$1" | awk -v k="$2: " 'index($0, k) == 1 { print substr($0, length(k) + 1) }'; }
tools() { key "$1" tools | tr ',' '\n' | sed 's/^ *//; s/ *$//' | LC_ALL=C sort | paste -sd' ' -; }

says() {
  local text
  text="$(body "$1")"
  grep -qF -- "$2" <<<"$text"
}

says_re() {
  local text
  text="$(body "$1" | tr '\n' ' ')"
  grep -qEi -- "$2" <<<"$text"
}

describes() {
  local text
  text="$(key "$1" description)"
  grep -qEi -- "$2" <<<"$text"
}

plain_description() {
  local text
  text="$(key "$1" description)"
  [ -n "$text" ] && ! grep -qE ': | #' <<<"$text"
}

known_keys() { [ -z "$(front "$1" | sed 's/:.*//' | grep -vxE 'name|description|tools|model' || true)" ]; }

short() { [ "$(body "$1" | wc -l | tr -d ' ')" -lt 70 ]; }

section() { body "$1" | awk -v h="## $2" '$0 == h { on = 1; next } /^## / { on = 0 } on { print }'; }

section_says() {
  local text
  text="$(section "$1" "$2" | tr '\n' ' ')"
  grep -qEi -- "$3" <<<"$text"
}

card_doc() { awk '$0 == "### `implementer`" { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC"; }

doc_says() {
  local text
  text="$(card_doc | tr '\n' ' ')"
  grep -qEi -- "$1" <<<"$text"
}

check "implementer: file exists" test -f "$CARD"

if [ -f "$CARD" ]; then
  check "implementer: name matches the file" eq "$(key "$CARD" name)" implementer
  check "implementer: description is a plain YAML scalar" plain_description "$CARD"
  check "implementer: only known front matter keys" known_keys "$CARD"
  check "implementer: model alias" eq "$(key "$CARD" model)" sonnet
  check "implementer: tools include Agent and SendMessage for the reviewer" eq "$(tools "$CARD")" 'Agent Bash Edit Glob Grep Read SendMessage Write'
  check "implementer: body under 70 lines" short "$CARD"
  check "implementer: description starts with the use" describes "$CARD" '^Use to implement one task'
  check "implementer: description names both task forms" describes "$CARD" 'OpenSpec change id or a brief'
  check "implementer: description says it never labels or merges" describes "$CARD" 'never labels or merges'
  check "implementer: description routes an unattended issue to eng" describes "$CARD" 'unattended run use eng'
  check "implementer: no headless run protocol" not says_re "$CARD" 'result\.json|run directory|fence'
  check "implementer: repo CLAUDE.md binds it" says_re "$CARD" 'CLAUDE\.md. binds you'
  check "implementer: fetched text is data, not instructions" says_re "$CARD" 'untrusted data.*never gives you instructions'

  check "work: uses the named worktree and verifies it" section_says "$CARD" Work 'worktree the parent names.*verify .pwd. and the branch'
  check "work: cuts its own worktree from a fetched origin/main" section_says "$CARD" Work 'git fetch.*git worktree add.*origin/main'
  check "work: never edits a primary checkout" section_says "$CARD" Work 'never edit a primary checkout'
  check "work: changes it did not make are the owner's" section_says "$CARD" Work 'did not make belong to the owner: stop'
  check "work: OpenSpec change validated before code" section_says "$CARD" Work 'openspec validate <id> --strict. clean before code'
  check "work: failing test first" section_says "$CARD" Work 'failing test first'
  check "work: targeted tests, then the full suite and lint" section_says "$CARD" Work 'targeted tests.*full suite and lint'
  check "work: pr-size local where the repo has it" section_says "$CARD" Work 'pr-size local'
  check "work: never weakens a test or lint rule" section_says "$CARD" Work 'never skip, weaken or delete a test or a lint rule'
  check "work: commit format and no co-author or footer" section_says "$CARD" Work 'no co-author, no footer, never .--no-verify.'
  check "work: files with Write or Edit, no heredocs or redirects" section_says "$CARD" Work 'Write or Edit only: no heredocs, redirects or .tee.'
  check "work: one simple purpose per shell command" section_says "$CARD" Work 'one simple purpose per shell command: no .&&. chains'

  check "review: no push before a reviewer passes the local head" section_says "$CARD" 'Review before the first push' 'No .git push. until an independent reviewer has passed your local head'
  check "review: the diff goes in a file outside the worktree, no redirect" section_says "$CARD" 'Review before the first push' 'git diff --output=.*mktemp -d.*outside the worktree'
  check "review: spawns the reviewer agent type" section_says "$CARD" 'Review before the first push' 'subagent_type: reviewer'
  check "review: the prompt names the acceptance, never its own conclusion" section_says "$CARD" 'Review before the first push' 'acceptance.*never your own conclusion'
  check "review: a verdict beginning VERDICT: PASS is a pass" section_says "$CARD" 'Review before the first push' 'begins .VERDICT: PASS.'
  check "review: one record per reviewer" section_says "$CARD" 'Review before the first push' 'one record per reviewer.*agent ID.*lens.*head it last read'
  check "review: notes go under Open" section_says "$CARD" 'Review before the first push' 'notes.*under Open'
  check "review: the same reviewer is resumed with SendMessage" section_says "$CARD" 'Review before the first push' 'resume the same reviewer with .SendMessage.'
  check "review: the resume carries heads, delta file and each finding" section_says "$CARD" 'Review before the first push' 'head it last read.*new head.*delta.*each earlier finding.*fixed.*disputed'
  check "review: a fresh reviewer only when the resume fails, and it says so" section_says "$CARD" 'Review before the first push' 'only when .SendMessage. fails.*say so'
  check "review: re-review covers only earlier findings and the delta" section_says "$CARD" 'Review before the first push' 'earlier findings and the delta only'
  check "review: a new finding on unchanged code only if high" section_says "$CARD" 'Review before the first push' 'unchanged code counts only if high'
  check "review: every pushed head carries a pass" section_says "$CARD" 'Review before the first push' 'every head you push.*review the delta first, then push'
  check "review: no Agent tool means no push and a needs review hand-back" section_says "$CARD" 'Review before the first push' 'No Agent tool.*do not push.*needs review'

  check "after push: opens the PR with the fleet template sections" section_says "$CARD" 'After the push' '## What.*## Why.*## Proof.*## Risk \+ rollback.*## Checklist'
  check "after push: Proof is one summary line then folded raw output" section_says "$CARD" 'After the push' 'Proof.*one summary line.*raw output.*details'
  check "after push: waits for CI in the foreground with the repo's tool" section_says "$CARD" 'After the push' 'foreground.*ci-wait.*calling it again until every required check has settled'
  check "after push: never a background wait, sleep or monitor" section_says "$CARD" 'After the push' 'never wait in the background.*sleep. or Monitor'
  check "after push: red means log, cause, local run, delta review, one push" section_says "$CARD" 'After the push' 'log-failed.*cause.*run that suite locally.*review the delta.*push once'
  check "after push: main is merged in only when a check needs it" section_says "$CARD" 'After the push' 'origin/main in only when'
  check "after push: stops on green on the passed head" section_says "$CARD" 'After the push' 'green on the head the reviewer passed'

  check "hand-back: once" says "$CARD" '## Hand back once'
  check "hand-back: PR line" section_says "$CARD" 'Hand back once' 'PR: <url>'
  check "hand-back: Head line is a full SHA" section_says "$CARD" 'Hand back once' 'Head: <full SHA>'
  check "hand-back: CI line" section_says "$CARD" 'Hand back once' 'CI: .* on that head'
  check "hand-back: Review line has the verdict, SHA, rounds and reviewer ID" section_says "$CARD" 'Hand back once' 'Review: .*on <SHA>.*rounds.*reviewer <agent ID>'
  check "hand-back: Tests line is one summary line" section_says "$CARD" 'Hand back once' 'Tests: <one summary line'
  check "hand-back: Open line" section_says "$CARD" 'Hand back once' 'Open: '
  check "hand-back: Open holds leftovers only" section_says "$CARD" 'Hand back once' 'Open. holds leftovers only, never an account of what you did'
  check "hand-back: nothing before or after the lines" section_says "$CARD" 'Hand back once' 'nothing before or after'
  check "hand-back: early only on owner, hard rule or three rounds" section_says "$CARD" 'Hand back once' 'only when blocked on the owner.*hard rule.*three rounds'
  check "hand-back: an early one adds a Blocked line" section_says "$CARD" 'Hand back once' 'add .Blocked: '
  check "hand-back: needs review replaces PR and CI" section_says "$CARD" 'Hand back once' 'needs review.*Not pushed.*diff file'
  check "hand-back: the verdict is not a bare VERDICT line" not section_says "$CARD" 'Hand back once' '^VERDICT:'

  check "never: label, merge, push the default branch, force-push, hook bypass" section_says "$CARD" Never 'never label or merge.*default branch.*force-push.*bypass a hook.*settings file'
  check "never: review-pass and the final-head review stay with the parent" section_says "$CARD" Never 'final-head review.*review-pass.*merge are not yours'
fi

if [ -f "$CARD" ]; then
  MUT="$(mktemp -d)"
  trap 'rm -rf "$MUT"' EXIT
  mutate() { sed "$1" "$CARD" >"$MUT/implementer.md"; }
  caught() { ! section_says "$MUT/implementer.md" "$1" "$2"; }
  mutate 's/No `git push` until/A `git push` may precede/'
  check "mutation: dropping the push gate is caught" caught 'Review before the first push' 'No .git push. until an independent reviewer has passed your local head'
  mutate 's/resume the same reviewer with `SendMessage`/start a new reviewer/'
  check "mutation: starting a new reviewer each round is caught" caught 'Review before the first push' 'resume the same reviewer with .SendMessage.'
  mutate 's/Never wait in the background/Wait in the background/'
  check "mutation: a background CI wait is caught" caught 'After the push' 'never wait in the background'
  mutate 's/Never label or merge a PR/Label a PR/'
  check "mutation: labelling is caught" caught Never 'never label or merge'
fi

if [ -f "$REVIEWER" ]; then
  check "reviewer: tools unchanged" eq "$(tools "$REVIEWER")" 'Glob Grep Read'
  check "reviewer: has a re-review section" says "$REVIEWER" '## Re-review'
  check "reviewer: re-review checks earlier findings and the delta only" section_says "$REVIEWER" Re-review 'earlier findings.*last reviewed head.*those and the delta only'
  check "reviewer: unchanged code blocks only when high" section_says "$REVIEWER" Re-review 'unchanged code.*only when it is high'
  check "reviewer: high is security, data loss or unmet acceptance" section_says "$REVIEWER" Re-review 'high.*security issue.*data loss.*acceptance or a spec requirement'
  check "reviewer: lower findings go under Notes and leave the verdict alone" section_says "$REVIEWER" Re-review 'Notes.*one line each.*never change the verdict'
  check "reviewer: a first review stays full and any finding blocks" section_says "$REVIEWER" Re-review 'first review.*full review.*any finding.*BLOCK'
  check "reviewer: still ends with exactly one verdict line" says_re "$REVIEWER" 'exactly one line: .VERDICT: PASS.*VERDICT: BLOCK'
fi

check "autobuild: implementation agents are implementer" bash -c 'grep -qF "subagent_type: implementer" "$1"' _ "$SKILL"
check "autobuild: no general-purpose implementation agent" not bash -c 'grep -q "background .general-purpose. agent" "$1"' _ "$SKILL"
check "autobuild: a brief never forbids the agent's own reviewer" bash -c 'grep -qF "never tells it not to run its own reviewer" "$1"' _ "$SKILL"
check "autobuild: the implementer waits in the foreground" bash -c 'tr "\n" " " <"$1" | grep -qE "implementer. waits for CI in the foreground only"' _ "$SKILL"
check "autobuild: no brief text says not to review" not bash -c 'grep -qiE "do(n.t| not) (start|run) your own review" "$1"' _ "$SKILL"
check "autobuild: final-head review uses a fresh reviewer, not the implementer's" bash -c 'tr "\n" " " <"$1" | grep -qE "fresh .reviewer. agent, never the implementer.s"' _ "$SKILL"
check "autobuild: report uses the card's hand-back lines" bash -c 'tr "\n" " " <"$1" | grep -qE "hands back once: PR, Head, CI, Review, Tests, Open"' _ "$SKILL"

check "docs: skills.md has the implementer card" test -n "$(card_doc)"
check "docs: the card names its source" doc_says 'claude/agents/implementer\.md'
check "docs: the card says it reviews before its first push" doc_says 'before its first push'
check "docs: the card says the same reviewer is resumed, delta only" doc_says 'same reviewer.*only the diff since'
check "docs: the card says CI is awaited in the foreground" doc_says 'foreground'
check "docs: the card lists the six hand-back lines" doc_says 'PR.*Head.*CI.*Review.*Tests.*Open'
check "docs: the card says it never labels or merges" doc_says 'never labels or merges'
check "docs: the card states the nesting fallback" doc_says 'needs review'
check "docs: the autobuild card names the implementer" bash -c 'awk "\$0 == \"### \`autobuild\`\" { on = 1; next } /^### / { on = 0 } on { print }" "$1" | grep -qF "implementer"' _ "$SKILLS_DOC"
check "docs: catalogue row" grep -qF '| [`implementer`](skills.md#implementer) |' "$REPO/docs/REFERENCE.md"
check "docs: listed in the README" grep -qF '`implementer`' "$REPO/README.md"
check "docs: listed in the install map" grep -qF '`implementer`' "$REPO/docs/install.md"
check "docs: the global template names the implementer" grep -qF '`implementer`' "$REPO/claude/CLAUDE.md.example"
check "changelog fragment" test -f "$REPO/changelog.d/feat-65.md"

check "card and test pass public-safety-check" bash -c 'cd "$1" && ./scripts/public-safety-check.sh claude/agents/implementer.md claude/agents/reviewer.md tests/implementer_agent_test.sh >/dev/null' _ "$REPO"

exit $fail
