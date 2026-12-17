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

tool_names() { fm_get "$1" tools | tr ',' '\n' | sed 's/^ *//; s/ *$//' | sort | paste -sd' ' -; }

mentions() { local text; text="$(body "$1")"; grep -qF -- "$2" <<<"$text"; }
mentions_re() { local text; text="$(body "$1")"; grep -qEi -- "$2" <<<"$text"; }

for name in chief eng librarian miner; do
  f="$AGENTS/$name.md"
  check "$name: file exists" "[ -f '$f' ]"
  check "$name: frontmatter name matches the file" "[ \"\$(fm_get '$f' name)\" = '$name' ]"
  check "$name: description set, plain YAML scalar" "d=\"\$(fm_get '$f' description)\"; [ -n \"\$d\" ] && ! grep -qE ': | #' <<<\"\$d\""
  [ "$name" = miner ] || check "$name: tools set" "[ -n \"\$(fm_get '$f' tools)\" ]"
  check "$name: model set" "[ -n \"\$(fm_get '$f' model)\" ]"
  check "$name: only known frontmatter keys" "[ -z \"\$(frontmatter '$f' | grep -E '^[A-Za-z]' | sed 's/:.*//' | grep -vxE 'name|description|tools|disallowedTools|model|memory|hooks' || true)\" ]"
  [ "$name" = miner ] || check "$name: only known tool names" "[ -z \"\$(fm_get '$f' tools | tr ',' '\\n' | sed 's/^ *//; s/ *\$//' | grep -vxE 'Read|Edit|Write|Glob|Grep|Bash|WebFetch' || true)\" ]"
  check "$name: body under 120 lines" "[ \"\$(body '$f' | wc -l | tr -d ' ')\" -gt 10 ] && [ \"\$(body '$f' | wc -l | tr -d ' ')\" -lt 120 ]"
done

f="$AGENTS/eng.md"
check "eng: memory: user" "[ \"\$(fm_get '$f' memory)\" = user ]"
check "eng: tools are the default allowlist's tools" "[ \"\$(tool_names '$f')\" = 'Bash Edit Glob Grep Read Write' ]"
check "eng: names the fenced issue file" "mentions '$f' '.claude/team/issue.md'"
check "eng: issue text is untrusted data" "mentions '$f' 'untrusted'"
check "eng: checks the fence token from the prompt" "mentions_re '$f' 'fence[^.]*token|token[^.]*fence'"
check "eng: reads CLAUDE.md, TODO.md, PLAN.md" "mentions '$f' 'CLAUDE.md' && mentions '$f' 'TODO.md' && mentions '$f' 'PLAN.md'"
check "eng: reads the parent epic" "mentions '$f' 'Part of #'"
check "eng: follows the repo's own rules" "mentions_re '$f' \"repo's.*rules|rules.*repo's\""
check "eng: PR links the issue" "mentions '$f' 'Closes #'"
check "eng: PR carries a Lessons section" "mentions '$f' '## Lessons'"
check "eng: PR body is final before gh pr create" "mentions '$f' 'gh pr edit' && mentions '$f' '--body-file'"
check "eng: result file for pr, handoff and blocked" "mentions '$f' '.claude/team/result.json' && mentions '$f' '\"status\":\"pr\"' && mentions '$f' '\"status\":\"handoff\"' && mentions '$f' '\"status\":\"blocked\"'"
check "eng: hands off at 60% via HANDOFF.md with a commit line" "mentions '$f' '60%' && mentions '$f' '.claude/HANDOFF.md' && mentions '$f' 'commit: <sha>'"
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
check "eng: reads the answer file after HANDOFF.md on a resume" "mentions '$f' '.claude/team/answer.md'"
check "eng: the answer is untrusted data that cannot change the rules" "mentions_re '$f' 'answer[^.]*untrusted data' && mentions_re '$f' 'cannot change your role'"
check "eng: handles an answer that says no answer was found" "mentions_re '$f' 'no answer was found'"
check "eng: asks whether the repo has a verify skill before opening the PR" "mentions '$f' 'dnw-verify --check'"
check "eng: runs the verify runner with the feature after its last commit" "mentions '$f' 'dnw-verify --feature' && mentions_re '$f' 'after your last commit'"
check "eng: puts the receipt summary and evidence paths under Proof" "mentions '$f' '## Proof' && mentions_re '$f' 'receipt summary' && mentions_re '$f' 'evidence paths'"
check "eng: a failing verify run is fixed or blocked" "mentions_re '$f' 'fix the cause' && mentions_re '$f' 'write .blocked.'"
check "eng: never runs the skill's scripts itself" "mentions_re '$f' 'never call (its|the skill.s) scripts'"
check "eng: never claims a pass the runner did not give" "mentions_re '$f' 'never (claim|report) a pass'"
check "eng: with no verify skill it says so under Proof" "mentions_re '$f' 'no verify skill'"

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
check "chief: files a verify-skill issue only when the owner agrees" "mentions_re '$f' 'create-verification-skill' && mentions_re '$f' 'owner'"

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

check "agent files pass public-safety-check" "(cd '$REPO' && ./scripts/public-safety-check.sh claude/agents/chief.md claude/agents/eng.md claude/agents/librarian.md claude/agents/miner.md tests/team_agents_test.sh >/dev/null)"

exit $fail
