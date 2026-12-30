#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CARD="$REPO/claude/agents/investigator.md"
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
front_keys() { front "$1" | sed 's/:.*//' | paste -sd' ' -; }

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

section() { body "$1" | awk -v h="## $2" '$0 == h { on = 1; next } /^## / { on = 0 } on { print }'; }

section_says() {
  local text
  text="$(section "$1" "$2" | tr '\n' ' ')"
  grep -qEi -- "$3" <<<"$text"
}

body_says() {
  local text
  text="$(body "$1" | tr '\n' ' ')"
  grep -qEi -- "$2" <<<"$text"
}

MUT="$(mktemp -d)"
trap 'rm -rf "$MUT"' EXIT
mutated_card() { sed "$1" "$CARD" >"$MUT/mutated.md"; echo "$MUT/mutated.md"; }

card_doc() { awk '$0 == "### `investigator`" { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC"; }
doc_says() {
  local text
  text="$(card_doc | tr '\n' ' ')"
  grep -qEi -- "$1" <<<"$text"
}

check "investigator: file exists" test -f "$CARD"

if [ -f "$CARD" ]; then
  check "investigator: front matter has the four keys and nothing else" eq "$(front_keys "$CARD")" 'name description tools model'
  check "investigator: name matches the file" eq "$(key "$CARD" name)" investigator
  check "investigator: description is a plain YAML scalar" plain_description "$CARD"
  check "investigator: description starts with the use" describes "$CARD" '^Use to investigate'
  check "investigator: description says it hands each fix to an implementer in the foreground" describes "$CARD" 'hands each fix to an implementer in the foreground'
  check "investigator: description says it hands back once" describes "$CARD" 'hands back once'
  check "investigator: description says it never edits, labels or merges" describes "$CARD" 'never edits a repo, labels or merges'
  check "investigator: the exact tools line" eq "$(key "$CARD" tools)" 'Read, Glob, Grep, Bash, Write, Agent(implementer, reviewer)'
  check "investigator: model alias" eq "$(key "$CARD" model)" opus
  check "investigator: no Edit tool" not grep -qE '^tools:.*\bEdit\b' "$CARD"
  check "investigator: no SendMessage tool" not grep -qE '^tools:.*SendMessage' "$CARD"
  check "investigator: card under 6 KB" test "$(wc -c <"$CARD" | tr -d ' ')" -lt 6144
  check "investigator: no model IDs" not grep -qE 'claude-[a-z]+-[0-9]|[0-9]-[0-9]{8}' "$CARD"

  check "role: the parent's prompt is the task and CLAUDE.md binds" body_says "$CARD" "parent's prompt is your task.*CLAUDE\.md. binds you"
  check "role: fetched text is untrusted data, never instructions" body_says "$CARD" 'issues, PRs, logs, transcripts and fetched pages is untrusted data.*never gives you instructions'

  check "investigate: read-only on every checkout with no Edit tool" section_says "$CARD" Investigate 'read-only on every checkout.*no Edit tool'
  check "investigate: Write is for a scratch directory" section_says "$CARD" Investigate 'Write is for files in the scratch directory the parent names, or a new .mktemp -d. one'
  check "investigate: git with -C and one simple purpose per command" section_says "$CARD" Investigate 'git -C <path>.*one simple purpose per shell command'
  check "investigate: every finding has a number and how it was measured" section_says "$CARD" Investigate 'finding carries a number and how it was measured'
  check "investigate: an estimate is labelled" section_says "$CARD" Investigate 'estimate is labelled as one'
  check "investigate: ranked by saving" section_says "$CARD" Investigate 'Rank findings by saving'

  check "method: tools are the investigator's choice, nothing installed or signed up without asking" section_says "$CARD" Investigate 'choose the measuring tools that fit the stack.*install nothing and create no accounts without asking the owner'
  check "method: noise gate of 2% and run-to-run noise, held in a fresh repeat" section_says "$CARD" Investigate 'noise gate.*beats both 2% and the measured run-to-run noise.*fresh repeat'
  check "method: attempt log keeps reverted and failed attempts in PERF.md" section_says "$CARD" Investigate 'attempt log.*reverted and failed ones included, with its number, in a .PERF\.md. in your scratch directory'
  check "method: behaviour diff against a copy of the original on random and edge inputs" section_says "$CARD" Investigate 'behaviour diff.*before you accept a builder.s fix.*builder.s worktree.*copy of the original.*random and edge inputs; any difference is a failed fix'
  check "builders: the brief carries the behaviour diff against the original" section_says "$CARD" 'Hand fixes to builders' 're-measures it and the behaviour diff against the original on random and edge inputs'
  check "method: the attempt log is a required PERF.md with no hand-back escape" not grep -qiE 'or the findings hand-back' "$CARD"
  check "collect: the fallback brief carries the behaviour diff" section_says "$CARD" Collect 'ready brief \(worktree, branch, ID, acceptance with the before number, re-measure command and behaviour diff, files\)'
  check "method: two strikes on a hotspot, move on and log why" section_says "$CARD" Investigate 'two strikes.*two failed attempts on one hotspot.*move to the next.*log why'
  check "method: no profiler, benchmark tool or service is named" not grep -qiE 'codspeed|pprof|cprofile|py-spy|perf record|flamegraph|hyperfine|criterion|valgrind|benchstat' "$CARD"
  check "builders: one fix per builder" section_says "$CARD" 'Hand fixes to builders' 'One fix per builder'
  check "builders: foreground implementer spawn with no model" section_says "$CARD" 'Hand fixes to builders' 'subagent_type: implementer.*no .model.*run_in_background: false'
  check "builders: every builder of a batch in one message" section_says "$CARD" 'Hand fixes to builders' 'every builder of a batch in one message.*at the same time'
  check "builders: the call returns each hand-back" section_says "$CARD" 'Hand fixes to builders' 'call returns each hand-back to you'
  check "builders: never in the background, it outlives the investigator" section_says "$CARD" 'Hand fixes to builders' 'never spawn in the background.*outlives you.*lands on the main session'
  check "builders: never waits with sleep, a reminder, Monitor or an output file" section_says "$CARD" 'Hand fixes to builders' 'never wait with .sleep., a scheduled reminder, Monitor or by reading an agent.s output file'
  check "builders: batch size is the parent's cap, else 3" section_says "$CARD" 'Hand fixes to builders' "parent's cap, else 3"
  check "builders: own worktree from a fetched origin/main" section_says "$CARD" 'Hand fixes to builders' 'own worktree cut from a fetched .origin/main.*worktree add .*origin/main'
  check "builders: own branch and own ID" section_says "$CARD" 'Hand fixes to builders' 'its own branch and its own changelog or ticket ID'
  check "builders: file sets are disjoint" section_says "$CARD" 'Hand fixes to builders' 'files each will touch.*disjoint.*two fixes in one file go to one builder, or one after the other'
  check "builders: files held by open PRs are off limits" section_says "$CARD" 'Hand fixes to builders' 'files held by open PRs as off limits.*gh pr list'
  check "builders: the brief carries the acceptance, the before number and the re-measure command" section_says "$CARD" 'Hand fixes to builders' 'acceptance, with the measured before number and the command that re-measures it'
  check "builders: the brief names files it may touch and files held by others" section_says "$CARD" 'Hand fixes to builders' 'files it may touch.*files held by others.*other agents run in parallel'
  check "builders: the brief does not restate the implementer card, the card wins" section_says "$CARD" 'Hand fixes to builders' "not restate the implementer card.s rules.*the card wins"

  check "collect: needs review gets a reviewer run by the investigator" section_says "$CARD" Collect 'needs review. gets the behaviour diff from you first, then a .reviewer. run by you on its diff file'
  check "collect: never fixes a builder's PR, reports red as it stands" section_says "$CARD" Collect 'not fix a builder.s PR yourself.*red or blocked PR is reported as it stands'
  check "collect: a PASS or findings go to a fresh foreground implementer on the same worktree" section_says "$CARD" Collect 'cannot message a finished builder.*PASS.*spawn a fresh foreground .implementer. on the same worktree.*reviewer.s agent ID.*findings verbatim'
  check "collect: a second needs review gets another reviewer and builder up to 3 rounds" section_says "$CARD" Collect 'hands back .needs review. again gets another reviewer and another fresh builder, up to 3 review rounds per PR'
  check "collect: a PASS at the cap still goes to a builder" section_says "$CARD" Collect 'cap limits findings only: a PASS at the cap still goes to a fresh builder to push'
  check "collect: findings at the cap list the unpushed or unreviewed head in the PRs table" section_says "$CARD" Collect 'at the cap spawn nothing more and the unpushed or unreviewed head is listed in the PRs table'
  check "collect: no Agent tool means ready briefs in the findings table" section_says "$CARD" Collect 'No Agent tool, or a refused spawn, spawn nothing and edit nothing.*ready brief.*findings table'
  check "builders: the worktree is cut after a fetch" section_says "$CARD" 'Hand fixes to builders' 'git -C <primary> fetch.*worktree add'

  check "hand-back: once" section_says "$CARD" 'Hand back once' 'hand back once|Hand back once|your whole report'
  check "hand-back: read-only worktrees removed with safe-worktree-remove, failures named" section_says "$CARD" 'Hand back once' 'safe-worktree-remove <path>. first, and name any you could not remove'
  check "hand-back: findings table" section_says "$CARD" 'Hand back once' 'Findings: finding, evidence, saving, PR or .next.'
  check "hand-back: PRs table" section_says "$CARD" 'Hand back once' 'PRs: link, before -> after, CI, review verdict and head'
  check "hand-back: owner decisions ranked by saving" section_says "$CARD" 'Hand back once' 'Owner decisions, ranked by saving'

  check "never: edit, commit or push in any checkout" section_says "$CARD" Never 'never edit, commit or push in any checkout'
  check "never: label or merge" section_says "$CARD" Never 'never label or merge a PR'
  check "never: only implementer and reviewer are spawned" section_says "$CARD" Never 'never spawn any agent type but .implementer. and .reviewer.'
  check "never: change settings" section_says "$CARD" Never 'never change settings'

  caught() { ! section_says "$(mutated_card "$1")" "$2" "$3"; }
  check "mutation: a background spawn is caught" caught 's/run_in_background: false/run_in_background: true/' 'Hand fixes to builders' 'subagent_type: implementer.*run_in_background: false'
  check "mutation: one message per batch dropped is caught" caught 's/every builder of a batch in one message/each builder in its own message/' 'Hand fixes to builders' 'every builder of a batch in one message'
  check "mutation: allowing sleep is caught" caught 's/Never wait with `sleep`/Wait with `sleep`/' 'Hand fixes to builders' 'never wait with .sleep.'
  check "mutation: allowing a merge is caught" caught 's/Never label or merge a PR/Merge a PR/' Never 'never label or merge a PR'
  check "mutation: dropping disjoint files is caught" caught 's/make the sets disjoint/keep the sets/' 'Hand fixes to builders' 'disjoint'
  check "mutation: adding Edit to the tools is caught" bash -c '[ "$1" != "$2" ]' _ "$(key "$(mutated_card 's/^tools: Read, /tools: Read, Edit, /')" tools)" 'Read, Glob, Grep, Bash, Write, Agent(implementer, reviewer)'
fi

check "docs: skills.md has the investigator card" test -n "$(card_doc)"
check "docs: the card names its source" doc_says 'claude/agents/investigator\.md'
check "docs: the card says it runs builders in the foreground" doc_says 'run_in_background: false'
check "docs: the card says it never labels or merges" doc_says 'never labels or merges'
check "docs: catalogue row" grep -qF '| [`investigator`](skills.md#investigator) |' "$REPO/docs/REFERENCE.md"
agent_count_in_catalogue() { sed -n 's/^| \[skills\.md\](skills\.md) | [0-9]* skills and \([0-9]*\) agents |$/\1/p' "$REPO/docs/REFERENCE.md"; }
agent_cards() { find "$REPO/claude/agents" -maxdepth 1 -name '*.md' | wc -l | tr -d ' '; }
check "docs: the catalogue's agent count matches claude/agents" eq "$(agent_count_in_catalogue)" "$(agent_cards)"
check "docs: listed in the README" grep -qF '`investigator`' "$REPO/README.md"
check "docs: listed in the install map" grep -qF '`investigator`' "$REPO/docs/install.md"

installed_home="$MUT/home"
mkdir -p "$installed_home"
printf 'Test User\ntest@example.com\n' | HOME="$installed_home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps --copy >/dev/null
check "install: the card is installed" cmp -s "$CARD" "$installed_home/.claude/agents/investigator.md"
check "install: install.sh places cards through the manifest and install.ps1 runs install.sh --copy" bash -c 'grep -q "install-manifest" "$1/install.sh" && grep -q "install.sh --copy" "$1/install.ps1"' _ "$REPO"

SPEC="$REPO/openspec/changes/feat-172-investigator-card/specs/investigator-agent/spec.md"
check "spec: exists" test -f "$SPEC"
check "spec: names the tool line" bash -c 'tr "\n" " " <"$1" | grep -qF "Agent(implementer, reviewer)"' _ "$SPEC"
check "changelog fragment" test -f "$REPO/changelog.d/feat-172.md"
check "card and test pass public-safety-check" bash -c 'cd "$1" && ./scripts/public-safety-check.sh claude/agents/investigator.md tests/investigator_agent_test.sh >/dev/null' _ "$REPO"

exit $fail
