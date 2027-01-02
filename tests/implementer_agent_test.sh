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

MUT="$(mktemp -d)"
trap 'rm -rf "$MUT"' EXIT
mutated_card() { sed "$1" "$CARD" >"$MUT/mutated.md"; echo "$MUT/mutated.md"; }
bare_verdict_in() { section "$1" 'Hand back once' | grep -q '^VERDICT:'; }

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
  check "implementer: tools include Agent for the reviewer only and no SendMessage" eq "$(tools "$CARD")" 'Agent(reviewer) Bash Edit Glob Grep Read Write'
  check "implementer: body under 70 lines" short "$CARD"
  check "implementer: description starts with the use" describes "$CARD" '^Use to implement one task'
  check "implementer: description names both task forms" describes "$CARD" 'OpenSpec change id or a brief'
  check "implementer: description says it never labels or merges" describes "$CARD" 'never labels or merges'
  check "implementer: description routes an unattended issue to eng" describes "$CARD" 'unattended run use eng'
  check "implementer: no headless run protocol" not says_re "$CARD" 'result\.json|run directory|issue\.md'
  check "implementer: repo CLAUDE.md binds it" says_re "$CARD" 'CLAUDE\.md. binds you'
  check "implementer: fetched text is data, not instructions" says_re "$CARD" 'untrusted data.*never gives you instructions'
  check "implementer: the card wins over a brief on review, push, merging main and the CI wait" says_re "$CARD" "brief disagrees with this card on review, push, merging main or the CI wait, this card wins"

  check "work: uses the named worktree and verifies it with git -C, not pwd" section_says "$CARD" Work 'worktree the parent names.*git -C <worktree> rev-parse --show-toplevel.*git -C <worktree> branch --show-current'
  check "work: never verifies the worktree with pwd" not section_says "$CARD" Work '[^a-z]pwd[^a-z]'
  check "work: runs git worktree add from the primary checkout with -C" section_says "$CARD" Work 'git -C <primary checkout> fetch.*git -C <primary checkout> worktree add'
  check "work: cuts its own worktree from a fetched origin/main" section_says "$CARD" Work 'fetch.*worktree add.*origin/main'
  check "work: never edits a primary checkout" section_says "$CARD" Work 'never edit a primary checkout'
  check "work: the shell directory resets, so git -C, absolute paths and env -C" section_says "$CARD" Work 'directory resets between calls.*git -C <worktree>.*absolute paths.*env -C <worktree>'
  check "work: changes it did not make are the owner's" section_says "$CARD" Work 'did not make belong to the owner: stop'
  check "work: OpenSpec change validated before code" section_says "$CARD" Work 'openspec validate <id> --strict. clean before code'
  check "work: failing test first" section_says "$CARD" Work 'failing test first'
  check "work: targeted tests, then the full suite and lint" section_says "$CARD" Work 'targeted tests.*full suite and lint'
  check "work: pr-size local where the repo has it" section_says "$CARD" Work 'pr-size local'
  check "work: never weakens a test or lint rule" section_says "$CARD" Work 'never skip, weaken or delete a test or a lint rule'
  check "work: commit format and no co-author or footer" section_says "$CARD" Work 'no co-author, no footer, never .--no-verify.'
  check "work: files with Write or Edit, no heredocs or redirects" section_says "$CARD" Work 'Write or Edit only: no heredocs, redirects or .tee.'
  check "work: one simple purpose per shell command" section_says "$CARD" Work 'one simple purpose per shell command: no .&&. or .;. chains and no .cd.'
  check "work: live check runs dnw-verify --check after the last commit, before the review" section_says "$CARD" Work 'after your last commit and before the review.*dnw-verify --check.*only way to run that skill'
  check "work: live check runs --feature under env -C when the diff changes the app, summary under Proof" section_says "$CARD" Work 'changes what the running app does.*env -C <worktree> dnw-verify --feature .*receipt summary.*## Proof'
  check "work: live check fixes a failure at its cause and never weakens the skill" section_says "$CARD" Work 'read the log paths it prints, fix the cause.*never weaken the skill'
  check "work: live check installs dependencies first and stays in the foreground under 270 s" section_says "$CARD" Work 'install the dependencies first as an ordinary step.*dnw-verify --feature.*270000.*never in the background'
  check "work: live check sets no --timeout below the runner default" not section_says "$CARD" Work 'dnw-verify --feature[^`]*--timeout'
  check "work: live check that cannot finish in 270 s is reported under Proof and Open, not looped" section_says "$CARD" Work 'failure you cannot fix \(no Docker or Chrome, missing local keys, the Bash timeout firing with exit 143 and no receipt, its logs in .\.claude/team/verify/<timestamp>/.\).*reproduces once on a worktree of the base, in code your diff does not touch, is not a pass.*## Proof. and .Open. with the log paths, and never loop or background it'
  check "work: the receipt goes after the pr-proof closing details, beside the declared-untested list, and survives regeneration" section_says "$CARD" Work 'receipt, or the no-skill line, goes after the .pr-proof. block.s closing .</details>., beside the declared-untested list, and is kept when Proof is regenerated'
  check "work: pr-push keeps only text after the Proof closing details, which is why the receipt goes there" grep -qF 'Text after the Proof block'"'"'s closing </details> and every other section are kept' "$REPO/bin/pr-push"
  check "work: a receipt marked uncommitted does not count" section_says "$CARD" Work 'receipt marked .\(uncommitted changes\). does not count'
  check "work: no skill or no app change is one Proof line and does not block" section_says "$CARD" Work 'no skill.*docs, tests, CI.*one line under .## Proof.*does not block'
  check "work: the receipt is tied to a commit, so only an app-changing later fix reruns it" section_says "$CARD" Work 'receipt names its commit.*later fix that changes what the app does.*again.*other fixes keep the receipt'

  check "review: no push before a reviewer passes the local head" section_says "$CARD" 'Review before the first push' 'No .git push. until an independent reviewer has passed your local head'
  check "review: the diff goes in a file outside the worktree, no redirect" section_says "$CARD" 'Review before the first push' 'diff --output=.*mktemp -d.*outside the worktree'
  check "review: spawns the reviewer agent type in the foreground" section_says "$CARD" 'Review before the first push' 'subagent_type: reviewer.*run_in_background: false'
  check "review: the prompt names the acceptance, never its own conclusion" section_says "$CARD" 'Review before the first push' 'acceptance.*never your own conclusion'
  check "review: a pass is a final line beginning VERDICT: PASS" section_says "$CARD" 'Review before the first push' 'pass is a final line that begins .VERDICT: PASS.'
  check "review: one record per lane" section_says "$CARD" 'Review before the first push' 'one record per review lane.*lens.*earlier findings.*head last reviewed'
  check "review: runs the reviewer card's Checklist on its own diff before the first push and before round 1" section_says "$CARD" 'Review before the first push' 'Before the first push and before round 1, Read the reviewer card.s .## Checklist. \(.~/.claude/agents/reviewer.md.\) and run it on your own diff'
  check "review: fixes every instance of a named finding class across the diff" section_says "$CARD" 'Review before the first push' 'every instance of a finding class across the diff, not just the cited line'
  check "review: the checklist is not copied into the implementer card" not says "$CARD" 'spec deltas name any older requirement'
  check "review: keeps every finding of every round verbatim in one file in its mktemp -d directory" section_says "$CARD" 'Review before the first push' 'every reviewer finding and every reviewer Note of every round verbatim, then your declared Open list .rows or .none.., in one file in your .mktemp -d. directory'
  check "review: the last reviewed head is kept for the final-head reviewer whether or not Prior findings is none" section_says "$CARD" 'Review before the first push' 'the full SHA of the last head a reviewer read.*whether or not `Prior findings` is `none`.*`Last reviewed head` next to `Prior findings`'
  check "hand-back: a Prior findings line names that file or none" section_says "$CARD" 'Hand back once' 'Prior findings: <absolute path, or none>'
  check "review: reviewer notes go under Open" section_says "$CARD" 'Review before the first push' 'notes.*under Open'
  check "review: a re-review is a fresh reviewer with the round history" section_says "$CARD" 'Review before the first push' 'spawn a fresh reviewer.*last reviewed head.*delta file.*full diff file.*every earlier finding verbatim.*fixed.*disputed'
  check "review: never resumes a reviewer, a nested reply goes to the main session" section_says "$CARD" 'Review before the first push' 'never resume a reviewer with .SendMessage.*reaches you only while you keep making tool calls.*lands in the main session'
  check "review: re-review covers only earlier findings and the delta" section_says "$CARD" 'Review before the first push' 'earlier findings and the delta only'
  check "review: a re-review is scope-locked to the earlier findings and the delta" section_says "$CARD" 'Review before the first push' 're-review is scope-locked: it covers the earlier findings and the delta only'
  check "review: every pushed head carries a pass" section_says "$CARD" 'Review before the first push' 'every head you push.*review the delta first, then push'
  check "review: a merge of main is reviewed by its own diff" section_says "$CARD" 'Review before the first push' 'merge of origin/main is a delta of its own.*remerge-diff.*out of scope'
  check "review: no Agent tool means no push and a needs review hand-back" section_says "$CARD" 'Review before the first push' 'No Agent tool.*do not push.*needs review'
  check "review: the parent resumes its own reviewer and writes back PASS with its agent ID, or findings" section_says "$CARD" 'Review before the first push' 'parent runs the reviewer.*resumes that same reviewer.*writes back .PASS. with the reviewer.s agent ID, or findings'
  check "review: on PASS it pushes and names that reviewer" section_says "$CARD" 'Review before the first push' 'On .PASS. push and go on from After the push.*naming that reviewer in .Review.'
  check "review: the reviewer agent ID is noted from the result" section_says "$CARD" 'Review before the first push' 'Note the agent ID in the result'
  check "review: on findings it fixes and hands back needs review again" section_says "$CARD" 'Review before the first push' 'on findings fix them.*delta file.*needs review. again'

  check "after push: opens the PR with the fleet template sections" section_says "$CARD" 'After the push' '## What.*## Why.*## Proof.*## Risk \+ rollback.*## Checklist'
  check "after push: gh pr create runs under env -C" section_says "$CARD" 'After the push' 'env -C <worktree> gh pr create'
  check "after push: the CI wait names the repo" section_says "$CARD" 'After the push' 'ci-wait <PR> -R <owner/repo>'
  check "after push: the PR body file lives outside the worktree" section_says "$CARD" 'After the push' 'body-file <file>. .the file in your .mktemp -d. directory, never in the worktree'
  check "after push: a repo with no checks gets CI none reported and no more waiting" section_says "$CARD" 'After the push' 'no checks gets .CI: none reported. and no further waiting'
  check "review: the merge delta is a file from remerge-diff, git 2.36 or newer, empty when clean" section_says "$CARD" 'Review before the first push' 'show --remerge-diff --format= --output=<file> <merge>. .git 2.36 or newer.*send that file.*empty file is a clean merge'
  check "after push: the PR body ends with a Lessons section of what surprised, or none" section_says "$CARD" 'After the push' 'Checklist.*then .## Lessons. last: one or two bullets on what surprised you, or .- none.'
  check "after push: ci-wait runs with a 270 s wait under a 300000 Bash timeout, inside the prompt cache window" section_says "$CARD" 'After the push' 'CI_WAIT_TIMEOUT=270 ci-wait.*Bash .timeout. set to 300000.*5 minutes.*calling it again until every required check has settled'
  check "after push: the old 570 s wait and 600000 timeout are gone" not section_says "$CARD" 'After the push' 'CI_WAIT_TIMEOUT=570|set to 600000'
  check "after push: ci-wait exits are told apart by their output" section_says "$CARD" 'After the push' 'exits 1 for a red check.*timed out.*call it again.*no checks reported after 60s.*gh pr checks.*lists none'
  check "after push: gh pr create has a title" section_says "$CARD" 'After the push' 'gh pr create --title .* --body-file'
  check "after push: the failed log is read for the named repo" section_says "$CARD" 'After the push' 'gh run view <run> -R <owner/repo> --log-failed'
  check "after push: a review after a red check names the last reviewed head even with no open finding" section_says "$CARD" 'After the push' 'names the last reviewed head even when no finding is open'
  check "review: a re-review round writes a new full diff file" section_says "$CARD" 'Review before the first push' 'write the delta file.*and a new full diff file'
  check "after push: Proof is made with pr-proof on the final head" section_says "$CARD" 'After the push' 'pr-proof -C <worktree> -- <test command>. on the final head'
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
  check "hand-back: a round is one reviewer verdict, the first included" section_says "$CARD" 'Hand back once' 'round is one reviewer verdict, the first included'
  check "hand-back: a Review line may carry one parenthetical" section_says "$CARD" 'Hand back once' 'at most one parenthetical'
  check "hand-back: early only on owner, hard rule or three rounds" section_says "$CARD" 'Hand back once' 'only when blocked on the owner.*hard rule.*three rounds'
  check "hand-back: three rounds means the same finding or the same check" section_says "$CARD" 'Hand back once' 'three BLOCKs on the same finding, or three red runs of one check'
  check "hand-back: an early one adds a Blocked line" section_says "$CARD" 'Hand back once' 'add .Blocked: '
  check "hand-back: needs review has its six fields" section_says "$CARD" 'Hand back once' 'needs review. is a hand-back before any push, not the report and not an early hand-back, and replaces the lines above: .Worktree.*Base.*Head.*not pushed.*Diff.*full diff file.*Tests.*Task'
  check "hand-back: needs review from round 2 adds the last reviewed head, the delta and the findings" section_says "$CARD" 'Hand back once' 'From round 2 add .Last reviewed.*head the parent.s reviewer last read.*Delta.*diff file since that head.*Findings.*fixed with its commit or disputed with'
  check "hand-back: the verdict is never a bare VERDICT line" not bare_verdict_in "$CARD"
  check "hand-back: the bare-line check can fail" bare_verdict_in "$(mutated_card 's/^Review: /VERDICT: /')"

  check "never: label, merge, push the default branch, force-push, hook bypass" section_says "$CARD" Never 'never label or merge.*default branch.*force-push.*bypass a hook.*settings file'
  check "never: review-pass and the final-head review stay with the parent" section_says "$CARD" Never 'final-head review.*review-pass.*merge are not yours'
fi

if [ -f "$CARD" ]; then
  caught() { ! section_says "$(mutated_card "$1")" "$2" "$3"; }
  check "mutation: dropping the push gate is caught" caught 's/No `git push` until/A `git push` may precede/' 'Review before the first push' 'No .git push. until an independent reviewer has passed your local head'
  check "mutation: resuming a reviewer is caught" caught 's/Never resume a reviewer with `SendMessage`/Resume the reviewer with `SendMessage`/' 'Review before the first push' 'never resume a reviewer with .SendMessage.'
  check "mutation: a background CI wait is caught" caught 's/Never wait in the background/Wait in the background/' 'After the push' 'never wait in the background'
  check "mutation: dropping the live check step is caught" caught '/^7\. Verify/,/^   - The receipt names its commit/d' Work 'after your last commit and before the review.*dnw-verify --check.*only way to run that skill'
  check "mutation: the live check pattern matches the unmutated card" section_says "$CARD" Work 'after your last commit and before the review.*dnw-verify --check.*only way to run that skill'
  check "mutation: labelling is caught" caught 's/Never label or merge a PR/Label a PR/' Never 'never label or merge'
fi

if [ -f "$REVIEWER" ]; then
  check "reviewer: model alias is opus" eq "$(key "$REVIEWER" model)" opus
  check "autobuild: the resumed reviewer keeps its Opus model" bash -c 'tr "\n" " " <"$1" | grep -qE "cannot change .model., so the reviewer you resume keeps +the model it started on.*not Sonnet"' _ "$SKILL"
  check "implementer: delta re-reviews run on sonnet, full reviews take no model" says_re "$CARD" 'reviewer with .model: sonnet. \(the first review and the final-head review take no .model.'
  check "reviewer: tools unchanged" eq "$(tools "$REVIEWER")" 'Glob Grep Read'
  check "reviewer: has a re-review section" says "$REVIEWER" '## Re-review'
  check "reviewer: re-review keys on the last reviewed head, earlier findings and the delta only" section_says "$REVIEWER" Re-review 'names the last reviewed head.*earlier findings it lists and the delta only'
  check "review: a re-review also blocks on new delta code with an error path or behaviour and no test" section_says "$CARD" 'Review before the first push' 'new code in the delta that adds an error path or new behaviour with no test blocks too'
  check "reviewer: a re-review is scope-locked to earlier findings and regressions" section_says "$REVIEWER" Re-review 'scope is locked.*whether each earlier finding is fixed and whether the fix introduced a regression'
  check "reviewer: new delta code with no test is medium and blocks" section_says "$REVIEWER" Re-review 'adds an error path or new behaviour with no test covering it is medium and blocks'
  check "reviewer: a break the delta causes elsewhere is part of the delta" section_says "$REVIEWER" Re-review 'break the delta causes elsewhere.*part of the delta'
  check "reviewer: outside the delta counts high, or medium for unmet acceptance or spec" section_says "$REVIEWER" Re-review 'high \(a security issue, data loss, or a crash or wrong result.*\) or medium because the task.s acceptance or a spec requirement is left unmet'
  check "implementer: outside the delta counts high, or medium for unmet acceptance or spec" says_re "$CARD" 'outside the delta counts only if high \(a security issue, data loss, or a crash or wrong result.*\) or medium because the acceptance or a spec requirement is unmet'
  check "reviewer: lower findings go under Notes and leave the verdict alone" section_says "$REVIEWER" Re-review 'Notes.*one line each.*never change the verdict'
  check "reviewer: a first review stays full under the same severity bar" section_says "$REVIEWER" Re-review 'first review: it stays a full review under the same bar'
  check "reviewer: still ends with exactly one verdict line" says_re "$REVIEWER" 'three lines.*Review scope: full.*Reviewed head: <full sha>.*exactly one verdict line: .VERDICT: PASS.*VERDICT: BLOCK'
fi

check "autobuild: implementation agents are implementer" bash -c 'grep -qF "subagent_type: implementer" "$1"' _ "$SKILL"
check "autobuild: no general-purpose agent anywhere in the skill" not bash -c 'grep -q "general-purpose" "$1"' _ "$SKILL"
check "autobuild: the worktree is verified with git -C, not pwd" bash -c 'tr "\n" " " <"$1" | grep -qE "verify them with .git -C <worktree>."' _ "$SKILL"
check "autobuild: no brief text says to verify pwd" not bash -c 'grep -q "verify .pwd." "$1"' _ "$SKILL"
check "autobuild: the card wins over a rule on review, push, merging main or the CI wait" bash -c 'tr "\n" " " <"$1" | grep -qE "rule +below disagrees with the card on review, push, merging main or the CI wait, the card wins"' _ "$SKILL"
check "autobuild: needs review resume carries the last reviewed head, the delta file and earlier findings with status" bash -c 'tr "\n" " " <"$1" | grep -qE "Last reviewed., .Delta. and .Findings.: resume that same reviewer.*sending the last reviewed head, the .Delta. file +and each earlier finding with its status"' _ "$SKILL"
check "autobuild: the PASS message carries the reviewer agent ID" bash -c 'tr "\n" " " <"$1" | grep -qE "message the agent .PASS. with the reviewer.s agent ID, or the findings"' _ "$SKILL"
check "autobuild: a brief never forbids the agent's own reviewer" bash -c 'grep -qF "never tells it not to run its own reviewer" "$1"' _ "$SKILL"
check "autobuild: the implementer waits in the foreground" bash -c 'tr "\n" " " <"$1" | grep -qE "implementer. waits for CI in the foreground only"' _ "$SKILL"
forbids_review() { grep -v 'never tells it not to run its own reviewer' "$1" | tr '\n' ' ' | grep -qiE "(don.t|do not|never|skip|without)[a-z ]{0,16}(your own|an own|own|a|its) review|no (own )?review before"; }
check "autobuild: no brief text says not to review" not forbids_review "$SKILL"
check "autobuild: the wording check catches a dont start your own reviewer brief" forbids_review <(printf '%s\n' "Don't start your own reviewer: I run it.")
check "autobuild: the wording check catches a skip your own review brief" forbids_review <(printf '%s\n' 'Skip your own review before pushing.')
check "autobuild: the final-head reviewer always gets a Prior findings field, none included" bash -c 'tr "\n" " " <"$1" | grep -qE "no Re-review inputs \(no delta file, so no delta scope\) but always a .Prior findings. field"' _ "$SKILL"
check "autobuild: Prior findings is the content of the file the hand-back names, or none" bash -c 'tr "\n" " " <"$1" | grep -qE "content of the file the hand-back.s .Prior findings. line names.*every finding of every earlier round.*or .none."' _ "$SKILL"
check "autobuild: the final-head prompt always carries Last reviewed head next to Prior findings, none or not" bash -c 'tr "\n" " " <"$1" | grep -qE "always next to it, .Last reviewed head: <full sha>. \(the SHA on the hand-back.s .Review. line\), whether or not +the findings are .none."' _ "$SKILL"
check "autobuild: the Prior findings field scope-locks the final-head reviewer, which still ends Review scope: full" bash -c 'tr "\n" " " <"$1" | grep -qE "field scope-locks it, and it still ends .Review scope: full."' _ "$SKILL"
check "autobuild: the final-head prompt gets the new-code file as context and not a delta scope" bash -c 'tr "\n" " " <"$1" | grep -qE "[Aa]lso give it .git diff <last reviewed head>\.\.HEAD. in a file as context: it marks the new code and is not a delta scope, so the verdict still ends .Review scope: full."' _ "$SKILL"
check "implementer: Prior findings is none when no round raised a finding" section_says "$CARD" 'Review before the first push' 'Prior findings. is .none. when no round raised a finding'
check "autobuild: the scope lock still blocks on untested new code added since the last reviewed head" bash -c 'tr "\n" " " <"$1" | grep -qE "lock still blocks on new code added since the last reviewed head that has an error path or new behaviour and no test"' _ "$SKILL"
check "docs: the reviewer card documents the checklist and Nothing else found" bash -c 'grep -qF "## Checklist" "$1" && grep -qF "Nothing else found." "$1"' _ "$SKILLS_DOC"
check "autobuild: rule 7 is pasted with its foreground form alone" bash -c 'tr "\n" " " <"$1" | grep -qE "paste rule 7 with its foreground form alone"' _ "$SKILL"
check "autobuild: a fresh reviewer per round, delta only" bash -c 'tr "\n" " " <"$1" | grep -qE "a fresh .reviewer. per round, delta only"' _ "$SKILL"
check "autobuild: needs review is resumed by the parent, which spawned the reviewer and stays running" bash -c 'tr "\n" " " <"$1" | grep -qE "needs review. and has pushed nothing.*resume that same reviewer with .SendMessage.*you spawned it and stay running, +so its reply reaches you"' _ "$SKILL"
check "autobuild: final-head review uses a fresh reviewer, not the implementer's" bash -c 'tr "\n" " " <"$1" | grep -qE "fresh .reviewer. agent with no .model. override \(the card.s Opus\), never the implementer.s"' _ "$SKILL"
check "autobuild: report uses the card's hand-back lines" bash -c 'tr "\n" " " <"$1" | grep -qE "hands back once: PR, Head, CI, Review, Tests, Open"' _ "$SKILL"

check "docs: skills.md has the implementer card" test -n "$(card_doc)"
check "docs: the card names its source" doc_says 'claude/agents/implementer\.md'
check "docs: the card says it reviews before its first push" doc_says 'before its first push'
check "docs: the card says a fresh reviewer per round, delta only" doc_says 'fresh reviewer.*only the diff since'
check "docs: the card says why it never resumes a reviewer" doc_says 'no SendMessage because a reply reaches a nested agent only while it keeps making tool calls.*lands in the main session.*never resumes a reviewer'
check "docs: the card says CI is awaited in the foreground" doc_says 'foreground'
check "docs: the card lists the seven hand-back lines" doc_says 'PR.*Head.*CI.*Review.*Tests.*Open.*Prior findings'
check "docs: the card says its PR body ends with Lessons" doc_says 'PR body ends with a .## Lessons. section'
check "docs: the card says the hand-back names the Prior findings file for the final-head reviewer" doc_says 'Prior findings.*every finding of every round.*final-head reviewer'
check "docs: the card says untested new error-path code blocks a re-review" doc_says 'new code in the delta with an error path or behaviour and no test blocks'
check "docs: the card says it runs dnw-verify after its last commit and keeps the receipt unless a later fix changes the app" doc_says 'after its last commit.*dnw-verify --check.*dnw-verify --feature.*receipt summary.*only a later fix that changes the app is verified again'
check "docs: the card says it never labels or merges" doc_says 'never labels or merges'
check "docs: the card states the nesting fallback" doc_says 'needs review'
check "docs: the autobuild card names the implementer" bash -c 'awk "\$0 == \"### \`autobuild\`\" { on = 1; next } /^### / { on = 0 } on { print }" "$1" | grep -qF "implementer"' _ "$SKILLS_DOC"
check "docs: catalogue row" grep -qF '| [`implementer`](skills.md#implementer) |' "$REPO/docs/REFERENCE.md"
agent_count_in_catalogue() { sed -n 's/^| \[skills\.md\](skills\.md) | [0-9]* skills and \([0-9]*\) agents |$/\1/p' "$REPO/docs/REFERENCE.md"; }
agent_cards() { find "$REPO/claude/agents" -maxdepth 1 -name '*.md' | wc -l | tr -d ' '; }
check "docs: the catalogue's agent count matches claude/agents" eq "$(agent_count_in_catalogue)" "$(agent_cards)"
check "docs: listed in the README" grep -qF '`implementer`' "$REPO/README.md"
check "docs: listed in the install map" grep -qF '`implementer`' "$REPO/docs/install.md"
check "docs: the global template names the implementer" grep -qF '`implementer`' "$REPO/claude/CLAUDE.md.example"
check "docs: the template's targeted-tests rule excludes the implementer" grep -qE 'Parallel fan-out agents other than .implementer.: targeted tests only' "$REPO/claude/CLAUDE.md.example"
check "docs: the template says the implementer runs the full suite and is reviewed before its first push" grep -qE 'implementer. runs the full suite and gets its review passed before its first push' "$REPO/claude/CLAUDE.md.example"
reviewer_doc() { awk '$0 == "### `reviewer`" { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC"; }
reviewer_doc_says() { reviewer_doc | tr '\n' ' ' | grep -qE "$1"; }
check "docs: the reviewer card says re-review keys on the prompt naming the last reviewed head" reviewer_doc_says 'Re-review. section applies when the prompt names the last reviewed head.*scope is locked.*break the delta causes elsewhere counts as delta'
check "docs: the needs review resume sends the last reviewed head, the delta file and the findings" doc_says 'sending the last reviewed head, the delta file and each earlier finding with its status'
git_in() { local repo="$1"; shift; git -C "$repo" -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
remerge_supported() { git --version | awk '{ split($3, v, "."); exit !(v[1] > 2 || (v[1] == 2 && v[2] >= 36)) }'; }

merge_fixture() {
  local repo="$1" kind="$2"
  git init -q -b main "$repo"
  printf 'one\n' >"$repo/a.txt"
  git_in "$repo" add a.txt
  git_in "$repo" commit -q -m base
  git_in "$repo" switch -q -c topic
  printf 'topic\n' >"$repo/b.txt"
  git_in "$repo" add b.txt
  git_in "$repo" commit -q -m topic
  git_in "$repo" switch -q main
  if [ "$kind" = clean ]; then printf 'main\n' >"$repo/c.txt"; else printf 'main\n' >"$repo/b.txt"; fi
  git_in "$repo" add .
  git_in "$repo" commit -q -m main
  git_in "$repo" switch -q topic
  git_in "$repo" merge -q --no-ff -m merge main >/dev/null 2>&1 || true
  if [ "$kind" != clean ]; then
    printf 'resolved\n' >"$repo/b.txt"
    git_in "$repo" add b.txt
    git_in "$repo" commit -q -m merge
  fi
}

card_merge_delta_bytes() {
  local repo="$1" cmd out words
  out="$repo/delta.out"
  cmd="$(body "$CARD" | grep -o 'git -C <worktree> show [^`]*' | head -1)"
  cmd="${cmd//<worktree>/$repo}"
  cmd="${cmd//<file>/$out}"
  cmd="${cmd//<merge>/HEAD}"
  read -r -a words <<<"$cmd"
  "${words[@]}"
  wc -c <"$out" | tr -d ' '
}

plain_merge_delta_bytes() {
  git -C "$1" show --remerge-diff --output="$1/plain.out" HEAD
  wc -c <"$1/plain.out" | tr -d ' '
}

if remerge_supported; then
  merge_fixture "$MUT/clean" clean
  merge_fixture "$MUT/conflict" conflict
  clean_bytes="$(card_merge_delta_bytes "$MUT/clean")"
  card_merge_delta_bytes "$MUT/conflict" >/dev/null
  check "merge delta: the card's command gives an empty file for a clean merge" eq "$clean_bytes" 0
  check "merge delta: the card's command shows the resolution of a conflicted merge" grep -q '^diff' "$MUT/conflict/delta.out"
  check "merge delta: without --format= even a clean merge is not empty" test "$(plain_merge_delta_bytes "$MUT/clean")" -gt 0
else
  check "merge delta: skipped, git older than 2.36" true
fi

branch_table() { section "$CARD" 'Review before the first push' | tr '\n' ' '; }
table_says() { grep -qF -- "$1" <<<"$(branch_table)"; }
check "branch table: lists only the branches it declares untested, each with Open and a reason" table_says 'list only the conditional branches, early returns, guards, fallbacks and error paths the diff adds or changes that you declare untested, as `| Branch | File:line | Open: <why> |` rows'
check "branch table: coverage and the reviewer cover the rest" table_says 'coverage and the reviewer cover the rest'
check "branch table: goes in the PR body under Proof and in the reviewer prompt" table_says 'under `## Proof` and in the reviewer prompt'
check "branch table: a missing untested branch is a sweep failure that redoes the whole list" table_says 'a sweep failure: Grep the repo for the pattern and redo the whole list'
check "branch table: refers to the reviewer class sweep" table_says 'class sweep in the reviewer card'
check "branch table: no full hand-written table" not table_says 'write the table'
check "branch table: never every branch, only the declared untested ones" not table_says 'list every'
check "branch table: an empty list is the single line none" table_says 'or the single line `none` when nothing is untested'
check "prior findings file: holds Notes as well as findings" table_says 'Keep every reviewer finding and every reviewer Note of every round verbatim'
check "prior findings file: holds the declared Open list, rows or none" table_says 'then your declared Open list (rows or `none`), in one file'
check "prior findings file: none only when no finding, no Note and an Open list of none" table_says 'is `none` when no round raised a finding or a Note and the declared Open list is `none`'
check "branch table: Proof keeps the list when it is regenerated" section_says "$CARD" 'After the push' 'paste what it prints.*Then add the declared-untested list under it, and keep it whenever Proof is regenerated'
check "fix scope: rounds 2 and later fix only the findings, no new harness, checker or framework" table_says 'From round 2 on, fix only the findings: no new harness, checker, test framework or extras beyond what a finding needs'
check "verdict file: saved byte-for-byte, never shortened, reformatted or trimmed" table_says 'Save a reviewer'"'"'s report to a verdict file byte-for-byte, with no shortened paths, reformatting or trimming'
check "verdict file: too long or unsafe is said in the hand-back, not edited" table_says 'when it is too long or holds something unsafe, say so in the hand-back instead of editing it'
check "sticky grades: later reviewers get earlier findings, Notes and the Open list" table_says 'Every later reviewer gets all earlier findings and Notes and your declared Open list'
check "branch table: the reviewer card has the class sweep it refers to" grep -qF 'Report a finding class once' "$REVIEWER"

SPEC="$REPO/openspec/changes/feat-65-implementer-agent/specs/implementer-agent/spec.md"
spec_says() { tr '\n' ' ' <"$SPEC" | grep -qE "$1"; }
LIVE_SPEC="$REPO/openspec/changes/feat-205-implementer-live-check/specs/implementer-agent/spec.md"
check "live-check spec: a failure the implementer cannot fix is reported, not looped, and the receipt survives pr-push" bash -c 'tr "\n" " " <"$1" | grep -qE "cannot fix \(no Docker or Chrome, missing local keys.*reproduces once on a worktree of the base.*never as a pass and never looped.*after the .pr-proof. block.s closing"' _ "$LIVE_SPEC"
check "spec: needs review is neither the hand-back nor an early one" spec_says 'needs review. is neither the hand-back nor an early one: it is a hand-back before any push'
check "spec: the PR body ends with a Lessons section" spec_says 'followed by a last .## Lessons. section of one or two bullets on what surprised it, or .- none.'
check "spec: ci-wait runs under the 10-minute Bash timeout" spec_says 'under the Bash tool.s 10-minute timeout \(600000\)'
CW_SPEC="$REPO/openspec/changes/fix-106-ci-wait-cache-window/specs/implementer-agent/spec.md"
AB_SPEC="$REPO/openspec/changes/fix-106-ci-wait-cache-window/specs/autobuild-skill/spec.md"
check "ci-wait window: the implementer spec delta names 270 s and 300000" sh -c "tr '\n' ' ' <'$CW_SPEC' | grep -qE 'CI_WAIT_TIMEOUT=270.*\(300000\).*5 minutes'"
check "ci-wait window: the autobuild spec delta names CI_WAIT_TIMEOUT=270" grep -q 'CI_WAIT_TIMEOUT=270' "$AB_SPEC"
for f in bin/ci-wait claude/skills/autobuild/SKILL.md docs/scripts.md; do
  check "ci-wait window: $f says 270, not 570" sh -c "grep -q 'CI_WAIT_TIMEOUT=270' '$REPO/$f' && ! grep -q '570' '$REPO/$f'"
done
check "spec: a repo with no checks gets CI none reported" spec_says 'no checks SHALL get .CI: none reported.'
check "spec: the merge delta is a file from remerge-diff" spec_says 'show --remerge-diff --format= --output=<file> <merge>. \(git 2.36 or newer'
check "changelog fragment" test -f "$REPO/changelog.d/feat-65.md"
check "changelog fragment says a fresh reviewer each round" grep -qF 'fresh independent `reviewer` pass its diff each round' "$REPO/changelog.d/feat-65.md"
stale_resume() { grep -iE 'same reviewer resumed|resumed review|resumes that same reviewer for (delta|re-review)|resumed reviewer' "$@" >/dev/null; }
check "no stale resume wording in the fragment, the reviewer docs, the tasks or the skill" not stale_resume "$REPO/changelog.d/feat-65.md" "$REPO/openspec/changes/feat-65-implementer-agent/tasks.md" "$SKILL" <(reviewer_doc)
check "the stale resume check can fail" stale_resume <(printf '%s\n' 'it resumes that same reviewer for delta-only re-reviews')

check "card and test pass public-safety-check" bash -c 'cd "$1" && ./scripts/public-safety-check.sh claude/agents/implementer.md claude/agents/reviewer.md tests/implementer_agent_test.sh >/dev/null' _ "$REPO"

exit $fail
