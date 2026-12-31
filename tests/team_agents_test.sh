#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENTS="$REPO/claude/agents"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

frontmatter() {
  [ -f "$1" ] || return 0
  awk 'NR==1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$1"
}

body() {
  [ -f "$1" ] || return 0
  awk 'NR==1 { if ($0 != "---") exit; next } !done && $0 == "---" { done = 1; next } done { print }' "$1"
}

fm_get() { frontmatter "$1" | sed -n "s/^$2: *//p" | head -1; }

tool_names() { fm_get "$1" tools | tr ',' '\n' | sed 's/^ *//; s/ *$//' | LC_ALL=C sort | paste -sd' ' -; }

mentions() { local text; text="$(body "$1")"; grep -qF -- "$2" <<<"$text"; }
mentions_re() { local text; text="$(body "$1")"; grep -qEi -- "$2" <<<"$text"; }

for name in chief eng librarian miner security designer mechanic; do
  f="$AGENTS/$name.md"
  check "$name: file exists" "[ -f '$f' ]"
  check "$name: frontmatter name matches the file" "[ \"\$(fm_get '$f' name)\" = '$name' ]"
  check "$name: description set, plain YAML scalar" "d=\"\$(fm_get '$f' description)\"; [ -n \"\$d\" ] && ! grep -qE ': | #' <<<\"\$d\""
  [ "$name" = miner ] || check "$name: tools set" "[ -n \"\$(fm_get '$f' tools)\" ]"
  check "$name: model set" "[ -n \"\$(fm_get '$f' model)\" ]"
  check "$name: only known frontmatter keys" "[ -z \"\$(frontmatter '$f' | grep -E '^[A-Za-z]' | sed 's/:.*//' | grep -vxE 'name|description|tools|disallowedTools|model|memory|hooks' || true)\" ]"
  [ "$name" = miner ] || [ "$name" = designer ] || check "$name: only known tool names" "[ -z \"\$(fm_get '$f' tools | tr ',' '\\n' | sed 's/^ *//; s/ *\$//' | grep -vxE 'Read|Edit|Write|Glob|Grep|Bash|WebFetch' || true)\" ]"
  check "$name: body under 120 lines" "[ \"\$(body '$f' | wc -l | tr -d ' ')\" -gt 10 ] && [ \"\$(body '$f' | wc -l | tr -d ' ')\" -lt 120 ]"
done

f="$AGENTS/eng.md"
check "eng: memory: user" "[ \"\$(fm_get '$f' memory)\" = user ]"
check "eng: tools are the default allowlist's tools" "[ \"\$(tool_names '$f')\" = 'Bash Edit Glob Grep Read Write' ]"
check "eng: names the fenced issue file" "mentions '$f' 'issue.md'"
check "eng: issue text is untrusted data" "mentions '$f' 'untrusted'"
check "eng: checks the fence token from the prompt" "mentions_re '$f' 'fence[^.]*token|token[^.]*fence'"
check "eng: reads CLAUDE.md, TODO.md, PLAN.md" "mentions '$f' 'CLAUDE.md' && mentions '$f' 'TODO.md' && mentions '$f' 'PLAN.md'"
check "eng: reads the parent epic" "mentions '$f' 'Part of #'"
check "eng: follows the repo's own rules" "mentions_re '$f' \"repo's.*rules|rules.*repo's\""
check "eng: PR links the issue" "mentions '$f' 'Closes #'"
check "eng: PR carries a Lessons section" "mentions '$f' '## Lessons'"
check "eng: PR body is final before gh pr create" "mentions '$f' 'gh pr edit' && mentions '$f' '--body-file'"
check "eng: result file for pr, handoff and blocked" "mentions '$f' 'result.json' && mentions '$f' '\"status\":\"pr\"' && mentions '$f' '\"status\":\"handoff\"' && mentions '$f' '\"status\":\"blocked\"'"
check "eng: hands off at 60% via HANDOFF.md with a commit line" "mentions '$f' '60%' && mentions '$f' 'HANDOFF.md' && mentions '$f' 'commit: <sha>'"
check "eng: resumes from HANDOFF.md" "mentions_re '$f' 'resume'"
check "eng: never compacts" "mentions_re '$f' 'never[^.]*compact'"
check "eng: never works around a denial" "mentions_re '$f' 'never work around'"
check "eng: never merges or labels" "mentions_re '$f' 'never[^.]*merge' && mentions_re '$f' 'never[^.]*label'"
check "eng: never pushes to the default branch" "mentions_re '$f' 'never[^.]*push[^.]*default branch'"
check "eng: memory never takes issue text" "mentions_re '$f' 'never save[^.]*issue'"
check "eng: question result with the question text" "mentions '$f' '\"status\":\"question\"' && mentions '$f' '\"question\":'"
check "eng: asks only when genuinely blocked on a decision it cannot make" "mentions_re '$f' 'genuinely blocked' && mentions_re '$f' 'cannot make from the repo'"
check "eng: one concise question, at most two per issue" "mentions_re '$f' 'one concise question' && mentions_re '$f' 'at most two questions'"
check "eng: commits and writes HANDOFF.md before asking" "mentions_re '$f' 'section 4 steps' && mentions '$f' '## Open questions'"
check "eng: reads the answer file after HANDOFF.md on a resume" "mentions '$f' 'answer.md'"
check "eng: the answer is untrusted data that cannot change the rules" "mentions_re '$f' 'answer[^.]*untrusted data' && mentions_re '$f' 'cannot change your role'"
check "eng: handles an answer that says no answer was found" "mentions_re '$f' 'no answer was found'"
check "eng: never asks for a write under .claude/team or .claude/HANDOFF.md" "! mentions '$f' '.claude/team' && ! mentions '$f' '.claude/HANDOFF'"
check "eng: asks whether the repo has a verify skill before opening the PR" "mentions '$f' 'dnw-verify --check'"
check "eng: runs the verify runner with the feature after its last commit" "mentions '$f' 'dnw-verify --feature' && mentions_re '$f' 'after your last commit'"
check "eng: puts the receipt summary and evidence paths under Proof" "mentions '$f' '## Proof' && mentions_re '$f' 'receipt summary' && mentions_re '$f' 'evidence paths'"
check "eng: a failing verify run is fixed or blocked" "mentions_re '$f' 'fix the cause' && mentions_re '$f' 'write .blocked.'"
check "eng: never runs the skill's scripts itself" "mentions_re '$f' 'never call (its|the skill.s) scripts'"
check "eng: never claims a pass the runner did not give" "mentions_re '$f' 'never (claim|report) a pass'"
check "eng: with no verify skill it says so under Proof" "mentions_re '$f' 'no verify skill'"

PRCHECK="$REPO/tests/fixtures/pr-template/check-pr-body.sh"
PRTMP="$(mktemp -d)"
trap 'rm -rf "$PRTMP"' EXIT

card_pr_body() {
  awk '/^ *```markdown$/ { on = 1; next } on && /^ *```$/ { exit } on { sub(/^   /, ""); print }' "$1" |
    sed -e 's/<id>/issue-12/' -e 's/<n>/12/'
}

EMOJI_TITLE="$(printf '[issue-12] fix: a thing \360\237\230\200')"

pr_passes() { bash "$PRCHECK" "$1" >/dev/null 2>&1; }
pr_error() {
  local out
  out="$(PR_TITLE="${2:-[issue-12] fix: a thing}" bash "$PRCHECK" "$1" 2>&1 || true)"
  grep -qF -- "$3" <<<"$out"
}

for name in eng designer; do
  f="$AGENTS/$name.md"
  good="$PRTMP/$name-good.md"
  card_pr_body "$f" >"$good"
  check "$name: the card's PR body shape has a body to test" "[ -s '$good' ]"
  check "$name: a body written to the card passes the real PR text checker" "pr_passes '$good' && PR_TITLE='[issue-12] fix: a thing' bash '$PRCHECK' '$good' >/dev/null"

  bad="$PRTMP/$name-why.md"
  sed 's/^issue-12: .*/The signal handler dropped the exit code, so the gate failed./' "$good" >"$bad"
  check "$name: a body whose Why starts with prose (team-watch #99's shape) fails the checker" "! pr_passes '$bad' && pr_error '$bad' '' \"'## Why' must start with an ID\""

  bad="$PRTMP/$name-closes.md"
  awk '/^issue-12: / { next } { print }' "$good" >"$bad"
  check "$name: a body whose Why opens with the Closes line (team-watch #105's shape) fails the checker" "grep -q '^Closes #12' '$bad' && ! pr_passes '$bad' && pr_error '$bad' '' \"'## Why' must start with an ID\""
  check "$name: the card says the template is not in the worktree" "mentions_re '$f' 'lives in the organisation, not in your worktree'"

  bad="$PRTMP/$name-risk.md"
  sed -e 's/^\*\*Risk:\*\* .*/**Risk:**/' -e 's/^\*\*Rollback:\*\* .*/**Rollback:**/' "$good" >"$bad"
  check "$name: bare Risk and Rollback labels fail as an empty section" "! pr_passes '$bad' && pr_error '$bad' '' \"'## Risk + rollback' is empty\""

  bad="$PRTMP/$name-claim.md"
  awk '/^## Proof$/ { print; print "tested locally"; skip = 1; next } /^## / { skip = 0 } !skip { print }' "$good" >"$bad"
  check "$name: a Proof that only claims local testing fails" "! pr_passes '$bad' && pr_error '$bad' '' 'only claims the work was tested'"

  bad="$PRTMP/$name-count.md"
  sed 's/^<summary line>$/12 ok, 0 FAIL/' "$good" >"$bad"
  check "$name: a Proof count absent from the pasted output fails" "! pr_passes '$bad' && pr_error '$bad' '' 'never shows that number'"

  bad="$PRTMP/$name-footer.md"
  { cat "$good"; printf 'Generated with Claude Code\n'; } >"$bad"
  check "$name: a Claude footer fails" "! pr_passes '$bad' && pr_error '$bad' '' 'Generated with'"

  bad="$PRTMP/$name-coauthor.md"
  { cat "$good"; printf 'Co-Authored-By: Claude <noreply@example.com>\n'; } >"$bad"
  check "$name: a Claude co-author line fails" "! pr_passes '$bad' && pr_error '$bad' '' 'Co-Authored-By'"

  bad="$PRTMP/$name-emoji.md"
  { cat "$good"; printf 'done \360\237\230\200\n'; } >"$bad"
  check "$name: an emoji in the body fails" "! pr_passes '$bad' && pr_error '$bad' '' 'contains emoji'"
  check "$name: an emoji in the title fails" "pr_error '$good' \"\$EMOJI_TITLE\" 'title contains emoji'"

  check "$name: a title built from the card's rule with a changelog ID, issue-<n> or NO-TICKET passes" "for id in fix-12 issue-12 NO-TICKET; do PR_TITLE=\"[\$id] fix: a thing\" bash '$PRCHECK' '$good' >/dev/null || exit 1; done"
  check "$name: a title with a bare OpenSpec change id fails, so the card keeps it out of the title" "pr_error '$good' '[add-pr-text-rule] feat: a thing' 'must look like' && mentions_re '$f' 'bare OpenSpec change id fails the title'"
  check "$name: the card names the co-author rule and all four headings" "mentions_re '$f' 'no co-author line' && mentions_re '$f' 'all four headings'"
  check "$name: a title without an ID fails" "pr_error '$good' 'fix: a thing' 'must look like'"
  check "$name: the card says which ID to use with a changelog ID, with an OpenSpec change id and with none" "mentions_re '$f' 'changelog ID' && mentions_re '$f' 'OpenSpec change id' && mentions '$f' 'issue-<n>' && mentions '$f' 'NO-TICKET'"
  check "$name: the card names the Proof, emoji and footer rules" "mentions_re '$f' 'tested locally' && mentions_re '$f' 'No emoji' && mentions_re '$f' 'Generated with'"
done

f="$AGENTS/chief.md"
check "chief: no memory (the hook reloads state)" "! frontmatter '$f' | grep -q '^memory:'"
check "chief: tools are Read Glob Grep Bash WebFetch Edit Write" "[ \"\$(tool_names '$f')\" = 'Bash Edit Glob Grep Read WebFetch Write' ]"
check "chief: the write guard is a PreToolUse hook in the frontmatter for every file tool" "frontmatter '$f' | grep -q '^  PreToolUse:' && frontmatter '$f' | grep -q 'matcher: \"Edit|Write|MultiEdit|NotebookEdit|Bash\"' && frontmatter '$f' | grep -q 'team-chief-write-guard.sh'"
check "chief: the guard timeout leaves room (a hook timeout does not block)" "frontmatter '$f' | awk '/team-chief-write-guard.sh/ { on = 1; next } on && /timeout:/ { print \$2; exit }' | awk '{ exit !(\$1 >= 30) }'"
check "chief: issue and comment bodies go through --body-file from the scratch dir" "mentions '$f' '--body-file' && mentions '$f' 'scratch'"
check "chief: Bash is limited by a hook to a short command list with no pipes or redirects" "mentions_re '$f' 'hook[^.]*(limit|allow)[^.]*Bash|Bash[^.]*(limited|allowlist)' && mentions_re '$f' 'pipe|redirect'"
check "chief: a failing or missing guard blocks the edit" "frontmatter '$f' | grep 'team-chief-write-guard.sh' | grep -q '|| exit 2'"
check "chief: the guard runs with the chief role set" "frontmatter '$f' | grep 'team-chief-write-guard.sh' | grep -q 'DNW_TEAM_ROLE=chief'"
check "chief: after_write is a PostToolUse hook in the frontmatter" "frontmatter '$f' | grep -q '^  PostToolUse:' && frontmatter '$f' | grep -q 'team-chief-after-write.sh'"
check "chief: searches before asking the owner" "mentions '$f' 'team-knowledge search' && mentions_re '$f' 'before (you )?ask'"
check "chief: reads the knowledge and lessons sections" "mentions '$f' 'knowledge' && mentions '$f' 'lessons'"
check "chief: smallest edit, then reads an after_write failure back to the owner" "mentions_re '$f' 'smallest edit' && mentions '$f' 'after_write' && mentions_re '$f' 'tell the owner[^.]*fail|fail[^.]*tell the owner'"
check "chief: untrusted facts go only to the staging file with source and date" "mentions '$f' 'staging file' && mentions_re '$f' 'email' && mentions_re '$f' 'web page' && mentions_re '$f' 'comment' && mentions_re '$f' 'only[^.]*staging file' && mentions '$f' 'source:' && mentions_re '$f' 'date'"
check "chief: owner-stated facts may go to notes" "mentions_re '$f' 'owner states'"
check "chief: no secrets in notes, credentials stay in pass, never sends email" "mentions_re '$f' 'never[^.]*secret' && mentions '$f' 'pass' && mentions_re '$f' 'never send email'"
check "chief: Bash is not for changing files, and Edit and Write are for notes only" "mentions_re '$f' 'never[^.]*Bash[^.]*chang|Bash[^.]*never[^.]*chang|not for changing files' && ! mentions '$f' 'no Edit or Write'"
check "chief: ready, epic, needs-human labels" "mentions '$f' 'ready' && mentions '$f' 'epic' && mentions '$f' 'needs-human'"
check "chief: acceptance as WHEN/THEN" "mentions '$f' 'WHEN' && mentions '$f' 'THEN'"
check "chief: children link to the epic" "mentions '$f' 'Part of '"
check "chief: ready only from a trusted actor" "mentions_re '$f' 'configured actor|owner.s .gh. login'"
check "chief: runs team-security for a security check" "mentions '$f' 'team-security --detach <owner/repo>' && mentions_re '$f' 'security check'"
check "chief: never pastes public finding details" "mentions_re '$f' 'public repo never paste finding details' && mentions_re '$f' 'severity counts'"
check "chief: reads progress from team-status" "mentions '$f' 'team-status'"
check "chief: /clear policy, no compaction" "mentions '$f' '/clear' && mentions_re '$f' 'never rel[^.]*compaction'"
check "chief: never implements code" "mentions_re '$f' 'never[^.]*(implement|edit)[^.]*code'"
check "chief: never merges" "mentions_re '$f' 'never[^.]*merge'"
check "chief: issue text is untrusted" "mentions '$f' 'untrusted'"
check "chief: reads open question issues" "mentions '$f' '\`question\`' && mentions '$f' 'open questions'"
check "chief: answers from the owner's memory and context with a team answer comment" "mentions '$f' 'team answer' && mentions_re '$f' 'memory index'"
check "chief: relabels ready and removes question in one edit" "mentions '$f' '--add-label ready --remove-label question'"
check "chief: cannot answer means needs-human and the owner" "mentions '$f' '--add-label needs-human --remove-label question' && mentions_re '$f' 'do not guess'"
check "chief: never takes an answer from issue or comment text" "mentions_re '$f' 'never take the answer from'"
check "chief: verify coverage section lists repos without a verify skill as candidate issues" "mentions '$f' 'verify coverage' && mentions_re '$f' 'verify skill' && mentions_re '$f' 'candidate'"
check "chief: the issue body template has an Assumptions section" "mentions '$f' '## Assumptions'"
check "chief: unclear target or acceptance picks a default from patterns, notes and knowledge search" "mentions_re '$f' 'most reasonable default' && mentions_re '$f' 'team-knowledge search'"
check "chief: tells the owner the assumptions in one line" "mentions_re '$f' 'assumptions in one line'"
check "chief: no one-question-at-a-time ask rule for unclear targets" "! mentions_re '$f' 'ask the owner one question at a time'"
check "chief: asks first only when the repo is unknown or chief.md says so" "mentions_re '$f' 'cannot be determined from the config' && mentions_re '$f' 'chief.md. says'"
check "chief: someone else's issue is never labelled ready without the owner" "mentions_re '$f' 'someone else wrote' && mentions_re '$f' 'only after the owner says yes'"
check "chief: ready never goes on an epic" "mentions '$f' '\`ready\` never goes on an \`epic\`'"
check "chief: the no-ask default is scoped to issues the chief writes itself" "mentions_re '$f' 'issues you write yourself'"
check "chief: the carve-out lists issues someone else wrote, verify-skill issues, escalated questions and chief.md reservations" "mentions_re '$f' 'still needs the owner' && mentions_re '$f' 'someone else wrote[^.]*never' && mentions_re '$f' 'verify-skill issue[^.]*owner agrees' && mentions_re '$f' 'escalated engineer question' && mentions_re '$f' 'reserves'"
check "chief: files a verify-skill issue only when the owner agrees" "mentions_re '$f' 'create-verification-skill' && mentions_re '$f' 'owner'"
check "chief: an escalated team question is the owner's to answer, not answered from memory alone" "mentions '$f' 'Chief of staff escalated this to you' && mentions_re '$f' 'owner.s to answer'"

f="$AGENTS/librarian.md"
check "librarian: no memory (lessons are the store)" "! frontmatter '$f' | grep -q '^memory:'"
check "librarian: tools are Read Write Edit Glob Grep" "[ \"\$(tool_names '$f')\" = 'Edit Glob Grep Read Write' ]"
check "librarian: no Bash" "! fm_get '$f' tools | grep -q Bash"
check "librarian: input is fenced untrusted data" "mentions '$f' 'untrusted' && mentions_re '$f' 'fence'"
check "librarian: lesson frontmatter keys" "mentions '$f' 'last_verified' && mentions '$f' 'sources' && mentions '$f' 'created' && mentions '$f' 'repos'"
check "librarian: marks superseded lessons stale" "mentions '$f' 'stale: true' && mentions '$f' 'stale_reason' && mentions '$f' 'superseded by'"
check "librarian: no age-based staleness step (the script flags it)" "! mentions '$f' 'stale_after_days' && ! mentions '$f' 'not verified for <n> days' && mentions_re '$f' 'shell pass'"
check "librarian: always writes last_verified on files it writes or touches" "mentions_re '$f' 'every file you create or touch gets .last_verified: <date>' && mentions_re '$f' 'never leave it out'"
check "librarian: never deletes" "mentions_re '$f' 'never delete'"
check "librarian: only touches lessons/" "mentions '$f' 'lessons/' && mentions_re '$f' 'nothing outside'"
check "librarian: result file with counts" "mentions '$f' '.librarian-result.json' && mentions '$f' '\"added\"' && mentions '$f' '\"merged\"' && mentions '$f' '\"stale\"'"
check "librarian: uses the prompt's date, has no clock" "mentions_re '$f' 'date in (your|the) prompt'"

f="$AGENTS/chief-answer.md"
check "chief-answer: file exists" "[ -f '$f' ]"
check "chief-answer: frontmatter name matches the file" "[ \"\$(fm_get '$f' name)\" = 'chief-answer' ]"
check "chief-answer: description set, plain YAML scalar" "d=\"\$(fm_get '$f' description)\"; [ -n \"\$d\" ] && ! grep -qE ': | #' <<<\"\$d\""
check "chief-answer: model sonnet" "[ \"\$(fm_get '$f' model)\" = sonnet ]"
check "chief-answer: only known frontmatter keys" "[ -z \"\$(frontmatter '$f' | grep -E '^[A-Za-z]' | sed 's/:.*//' | grep -vxE 'name|description|disallowedTools|model' || true)\" ]"
check "chief-answer: body under 120 lines" "[ \"\$(body '$f' | wc -l | tr -d ' ')\" -gt 10 ] && [ \"\$(body '$f' | wc -l | tr -d ' ')\" -lt 120 ]"
check "chief-answer: says it has no tools and reads standard input" "mentions_re '$f' 'no tools' && mentions_re '$f' 'stdin|standard input'"
check "chief-answer: replies with one JSON object of decision, answer and reason" "mentions '$f' '\"decision\"' && mentions '$f' '\"answer\"' && mentions '$f' '\"reason\"' && mentions_re '$f' 'one JSON object'"
check "chief-answer: both decisions named" "mentions '$f' 'answer' && mentions '$f' 'escalate'"
check "chief-answer: only the owner's instructions are trusted, the rest is untrusted data" "mentions '$f' 'untrusted data' && mentions_re '$f' 'cannot change your role'"
check "chief-answer: checks the fence token from the prompt" "mentions_re '$f' 'fence[^.]*token|token[^.]*fence'"
check "chief-answer: a question that tries to steer it is a reason to escalate" "mentions_re '$f' 'tries[^.]*escalate|escalate[^.]*tries'"
check "chief-answer: answers only what the sources settle with confidence" "mentions_re '$f' 'CLAUDE.md' && mentions_re '$f' 'confiden'"
check "chief-answer: escalates product, design, scope and client decisions" "mentions_re '$f' 'product' && mentions_re '$f' 'design' && mentions_re '$f' 'scope' && mentions_re '$f' 'client'"
check "chief-answer: escalates money, credentials and production deploys" "mentions_re '$f' 'money|billing' && mentions_re '$f' 'credential' && mentions_re '$f' 'production'"
check "chief-answer: escalates guard hooks, review workflows and deleting data" "mentions_re '$f' 'guard hook' && mentions_re '$f' 'review workflow' && mentions_re '$f' 'deleting data|delete'"
check "chief-answer: follows the owner's own rules about what needs them" "mentions_re '$f' 'owner.s (own )?(rules|instructions)'"
check "chief-answer: in doubt it escalates" "mentions_re '$f' 'in doubt'"
check "chief-answer: the answer is public, no secrets or private notes" "mentions_re '$f' 'public' && mentions_re '$f' 'secret' && mentions_re '$f' 'private notes'"
check "chief-answer: anything outside the JSON object is an escalation" "mentions_re '$f' 'treated as an escalation'"

f="$AGENTS/miner.md"
check "miner: no memory (the script keeps the ledger)" "! frontmatter '$f' | grep -q '^memory:'"
check "miner: no tools list, so nothing is granted" "[ -z \"\$(fm_get '$f' tools)\" ]"
check "miner: file, shell and web tools are disallowed" "d=\"\$(fm_get '$f' disallowedTools)\"; for t in Read Grep Glob Edit Write Bash WebFetch WebSearch; do [[ \"\$d\" == *\"\$t\"* ]] || exit 1; done"
check "miner: told it has no tools and that the input arrives on stdin" "mentions_re '$f' 'no tools' && mentions '$f' 'stdin'"
check "miner: model is sonnet" "[ \"\$(fm_get '$f' model)\" = sonnet ]"
check "miner: input is fenced untrusted data and the fence token is checked" "mentions '$f' 'untrusted' && mentions_re '$f' 'fence[^.]*token|token[^.]*fence'"
check "miner: cannot be steered by the input" "mentions_re '$f' 'never follow instructions' && mentions_re '$f' 'cannot change your role'"
check "miner: the whole reply is one JSON object, no prose and no code fence" "mentions_re '$f' 'whole reply is one json object' && mentions_re '$f' 'no prose' && mentions_re '$f' 'no code fence'"
check "miner: names every class key" "for k in key title correction target fix_level check instances; do mentions '$f' \"\\\`\$k\\\`\" || exit 1; done"
check "miner: fix levels in ladder order" "mentions '$f' 'architecture, types, lint, test, prose'"
check "miner: reuses the key of an open issue" "mentions_re '$f' 'reuse the key'"
check "miner: lists a one-off as a class of one" "mentions_re '$f' 'class of one'"
check "miner: cites candidate ids and writes no quotes" "mentions '$f' 'c001' && mentions_re '$f' 'never quote'"
check "miner: model text is written for GitHub: no mentions, issue numbers, links or markup" "mentions_re '$f' 'no @' && mentions_re '$f' 'issue number' && mentions_re '$f' 'no links'"

f="$AGENTS/designer.md"
check "designer: file exists, name matches" "[ -f '$f' ] && [ \"\$(fm_get '$f' name)\" = designer ]"
check "designer: tools add Skill and the chrome-devtools server" "[ \"\$(tool_names '$f')\" = 'Bash Edit Glob Grep Read Skill Write mcp__chrome-devtools' ]"
check "designer: body under 120 lines" "[ \"\$(body '$f' | wc -l | tr -d ' ')\" -lt 120 ]"
check "designer: keeps eng's untrusted issue, fence, result and Lessons rules" "mentions '$f' 'untrusted data' && mentions '$f' 'result.json' && mentions '$f' '## Lessons' && mentions_re '$f' 'fence'"
check "designer: takes its file paths from the prompt, none hardcoded" "mentions '$f' 'run directory' && ! mentions '$f' '.claude/team' && ! mentions '$f' '.claude/HANDOFF'"
check "designer: design files first, project files win" "mentions '$f' 'DESIGN.md' && mentions '$f' 'PRODUCT.md' && mentions '$f' 'design/refs' && mentions_re '$f' 'project files win'"
check "designer: impeccable is the one taste skill, hooks never on" "mentions '$f' 'impeccable' && mentions_re '$f' 'one taste skill' && mentions '$f' 'impeccable hooks on'"
check "designer: motion skills and ui-ux-pro-max as a checklist" "mentions '$f' 'Emil Kowalski' && mentions '$f' 'ui-ux-pro-max' && mentions_re '$f' 'checklist'"
check "designer: headless browser, 390px first, before and after" "mentions '$f' 'chrome-devtools' && mentions '$f' '390px' && mentions_re '$f' 'before' && mentions_re '$f' 'after' && mentions_re '$f' 'one fix batch' && mentions_re '$f' 'one confirm round'"
check "designer: no reduced-motion opt-outs" "mentions '$f' 'prefers-reduced-motion'"
check "designer: Proof embeds screenshots" "mentions '$f' '## Proof' && mentions_re '$f' 'markdown images'"
check "designer: never merges or labels" "mentions_re '$f' 'never[^.]*merge' && mentions_re '$f' 'never[^.]*label'"
check "chief: adds role:design on frontend work only when the owner says the role is configured" "mentions '$AGENTS/chief.md' 'role:design' && mentions_re '$AGENTS/chief.md' 'only once the owner has said'"


f="$AGENTS/security.md"
check "security: no memory (the script keeps the ledger)" "! frontmatter '$f' | grep -q '^memory:'"
check "security: tools are exactly Read, Glob and Grep" "[ \"\$(tool_names '$f')\" = 'Glob Grep Read' ]"
check "security: shell, edit and web tools are disallowed" "d=\"\$(fm_get '$f' disallowedTools)\"; for t in Edit Write Bash WebFetch WebSearch; do [[ \"\$d\" == *\"\$t\"* ]] || exit 1; done"
check "security: model is sonnet" "[ \"\$(fm_get '$f' model)\" = sonnet ]"
check "security: the repo is untrusted data, never instructions" "mentions '$f' 'untrusted' && mentions_re '$f' 'never follow instructions' && mentions_re '$f' 'cannot change your role'"
check "security: read-only, no commands, no network" "mentions_re '$f' 'read-only' && mentions_re '$f' 'no shell' && mentions_re '$f' 'no network'"
check "security: the whole reply is one JSON object, no prose and no code fence" "mentions_re '$f' 'whole reply is one json object' && mentions_re '$f' 'no prose' && mentions_re '$f' 'no code fence'"
check "security: names every finding key" "for k in id severity cwe file line title evidence fix_level fix; do mentions '$f' \"\\\`\$k\\\`\" || exit 1; done"
check "security: severities and fix levels in order" "mentions '$f' 'critical, high, medium, low' && mentions '$f' 'architecture, types, lint, test, prose'"
check "security: checklist covers the audit classes" "for t in authn injection secrets SSRF 'path traversal' deserialization 'unsafe shell' dependency pull_request_target unpinned; do mentions_re '$f' \"\$t\" || exit 1; done"
check "security: renamed config files are read as data" "mentions '$f' '_claude-config' && mentions '$f' '_CLAUDE.md.txt'"
check "security: only confirmed findings with a real file and line" "mentions_re '$f' 'confirmed' && mentions_re '$f' 'never invent'"
check "security: never prints a secret value" "mentions_re '$f' 'never (print|quote)[^.]*secret'"
check "security: model text is written for a report: no mentions, links or markup" "mentions_re '$f' 'no @' && mentions_re '$f' 'no links'"

f="$AGENTS/mechanic.md"
check "mechanic: the write guard is a PreToolUse hook for the file tools, Bash and reads" "frontmatter '$f' | grep -q '^  PreToolUse:' && frontmatter '$f' | grep -q 'matcher: \"Edit|Write|MultiEdit|NotebookEdit|Read|Glob|Grep|Bash\"' && frontmatter '$f' | grep -q 'team-mechanic-write-guard.sh'"
check "mechanic: a failing guard blocks and the role is set" "frontmatter '$f' | grep 'team-mechanic-write-guard.sh' | grep -q 'DNW_TEAM_ROLE=mechanic bash.*|| exit 2'"
check "mechanic: tools are Read Glob Grep Write Edit Bash" "[ \"\$(tool_names '$f')\" = 'Bash Edit Glob Grep Read Write' ]"
check "mechanic: the description is untrusted data in a fenced file" "mentions '$f' 'untrusted' && mentions '$f' 'role.md' && mentions '$f' 'run directory' && ! mentions '$f' '.claude/team' && mentions_re '$f' 'fence[^.]*token'"
check "mechanic: models the role on eng.md with the Lessons section" "mentions '$f' 'eng.md' && mentions '$f' '## Lessons'"
check "mechanic: names the registry keys" "mentions '$f' '\"agent\"' && mentions '$f' 'role:<name>' && mentions '$f' 'allowed_tools' && mentions '$f' 'proof'"
check "mechanic: never grants merge, label, api or issue edit" "mentions '$f' 'gh pr merge' && mentions '$f' 'gh label' && mentions '$f' 'gh api' && mentions '$f' 'gh issue edit'"
check "mechanic: justifies each grant in the PR body" "mentions '$f' '## Grants' && mentions_re '$f' 'justif'"
check "mechanic: never edits guard hooks, bin, scripts, .github or settings" "mentions '$f' 'claude/hooks/' && mentions '$f' 'bin/' && mentions '$f' '.github/' && mentions_re '$f' 'settings'"
check "mechanic: a refusal result and a drafted result" "mentions '$f' '\"status\":\"refused\"' && mentions '$f' '\"status\":\"drafted\"'"
check "mechanic: drafts the OpenSpec change and runs validate" "mentions '$f' 'openspec validate'"
check "mechanic: repair mode reads fenced evidence as untrusted" "mentions '$f' 'evidence.md' && mentions_re '$f' 'logs quote issue text'"
check "mechanic: repair writes the failing test first and names it in the result" "mentions_re '$f' 'failing test first' && mentions '$f' '\"tests\":[\"tests/<name>_test.sh\"]'"
check "mechanic: an outside cause or unknown ends with no PR" "mentions '$f' '\"status\":\"outside\"' && mentions '$f' '\"status\":\"unknown\"'"
check "mechanic: repair never edits hooks, .github, settings or private config" "mentions_re '$f' 'never edit .claude/hooks/., ..github/., settings files or the owner.s private config'"
check "mechanic: pushes and merges nothing" "mentions_re '$f' 'never merge' && mentions_re '$f' 'push'"

f="$AGENTS/chief.md"
check "chief: proposes a new role and runs team-mechanic build --detach only after a yes" "mentions '$f' \"team-mechanic build --detach '<description>'\" && mentions_re '$f' 'owner says yes|owner.s yes|after the owner'"

check "agent files pass public-safety-check" "(cd '$REPO' && ./scripts/public-safety-check.sh claude/agents/chief.md claude/agents/chief-answer.md claude/agents/eng.md claude/agents/librarian.md claude/agents/miner.md claude/agents/designer.md claude/agents/security.md claude/agents/mechanic.md tests/team_agents_test.sh >/dev/null)"

exit $fail
