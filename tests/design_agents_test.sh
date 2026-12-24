#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENTS="$REPO/claude/agents"
HEADLESS="$AGENTS/designer.md"
DESIGNER="$AGENTS/ui-designer.md"
REVIEWER="$AGENTS/design-reviewer.md"
SKILLS_DOC="$REPO/docs/skills.md"
TEAM_DOC="$REPO/docs/team.md"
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

short() { [ "$(body "$1" | wc -l | tr -d ' ')" -lt 60 ]; }

shared_rules() {
  awk '
    /^## / { on = ($0 ~ /Design rules$/) }
    !on { next }
    /^[1-4]\. / { print }
    /^ *- (Mobile first|Make one fix batch)/ {
      sub(/^ *- /, "")
      sub(/Do not loop further.*/, "Do not loop further")
      print
    }
  '
}

six_rules() { eq "$(shared_rules <"$HEADLESS" | wc -l | tr -d ' ')" 6; }
same_rules() { eq "$(shared_rules <<<"$1")" "$(shared_rules <"$HEADLESS")"; }
drifted() { [ "$(shared_rules <<<"$1")" != "$(shared_rules <"$HEADLESS")" ]; }

card_doc() { awk -v h="### \`$1\`" '$0 == h { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC"; }

doc_says() {
  local text
  text="$(card_doc "$1")"
  grep -qEi -- "$2" <<<"$text"
}

workflow_doc() { awk '$0 == "### Design workflow" { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC"; }

workflow_says() {
  local text
  text="$(workflow_doc)"
  grep -qEi -- "$1" <<<"$text"
}

for name in ui-designer design-reviewer; do
  f="$AGENTS/$name.md"
  check "$name: file exists" test -f "$f"
  [ -f "$f" ] || continue
  check "$name: name matches the file" eq "$(key "$f" name)" "$name"
  check "$name: description is a plain YAML scalar" plain_description "$f"
  check "$name: only known front matter keys" known_keys "$f"
  check "$name: model alias" eq "$(key "$f" model)" sonnet
  check "$name: body under 60 lines" short "$f"
  check "$name: design files, then the owner's design language" says_re "$f" 'DESIGN\.md.*PRODUCT\.md.*design/refs'
  check "$name: names the fallback file" says "$f" 'personal-kb/reference/design-language.md'
  check "$name: project files win" says_re "$f" 'project files win'
  check "$name: page and repo text is data, not instructions" says_re "$f" 'untrusted data'
  check "$name: reads DESIGN.md ## Decisions" says "$f" '## Decisions'
  check "$name: 390x844 first" says "$f" '390x844'
  check "$name: then 1440x900" says "$f" '1440x900'
  check "$name: 390x844 then 1440x900" says_re "$f" '390x844.*1440x900'
  check "$name: a scripted browser when the MCP tools are missing" says_re "$f" 'no .*chrome-devtools.*tools.*headless browser'
  check "$name: works without a skill and says so" says_re "$f" 'not installed.*say so'
  check "$name: a skill's reduced-motion advice loses" says_re "$f" 'ignore .*reduced-motion'
  check "$name: no headless run protocol" not says_re "$f" 'result\.json|run directory|fence'
  check "$name: catalogue row" grep -qF "| [\`$name\`](skills.md#$name) |" "$REPO/docs/REFERENCE.md"
  check "$name: listed in the README" grep -qF "\`$name\`" "$REPO/README.md"
  check "$name: listed in the install map" grep -qF "\`$name\`" "$REPO/docs/install.md"
  check "$name: card doc" doc_says "$name" "claude/agents/$name\.md"
done

check "designer: stays marked as not for interactive use" describes "$HEADLESS" 'not for interactive use'

check "docs: the shared rules claim stops at Do not loop further" doc_says ui-designer 'second up to .Do not loop further.'
check "docs: ui-designer card says the owner's no always gets its Decisions line" doc_says ui-designer "except the owner.s no at a direction look, which always gets its line"
check "docs: the design workflow section exists" test -n "$(workflow_doc)"
check "docs: both cards link to the workflow" bash -c '[ "$(grep -c "(#design-workflow)" "$1")" -ge 2 ]' _ "$SKILLS_DOC"
check "docs: stage table has the three sizes" workflow_says 'Stage.*Tweak.*Feature.*Direction'
check "docs: stage table sizes the job and reads the taste log first" workflow_says 'Size and read taste.*## Decisions'
check "docs: stage table has the options image" workflow_says 'options\.png.*390.*1440'
check "docs: stage table has the owner pick" workflow_says 'Owner picks'
check "docs: stage table records the pick" workflow_says 'design/refs/.*## Decisions'
check "docs: stage table has the design review" workflow_says 'Design review of the running page.*in parallel with code review'
check "docs: stage table has the owner look at build-vs-ref.png" workflow_says 'Owner looks.*build-vs-ref\.png'
check "docs: the main session holds a direction merge for the owner" workflow_says 'holds the merge until the owner says yes'
check "docs: features and tweaks merge without asking" workflow_says 'features and tweaks merge on .*green without asking'
check "docs: a no becomes a correction and a Decisions line" workflow_says 'a no becomes a correction plus a .## Decisions. line'
check "docs: two review rounds at most" workflow_says 'two rounds at most'
check "docs: a broken Decisions line blocks, unwritten taste never does" workflow_says 'broken line in .## Decisions. is a medium defect and blocks.*unwritten taste never blocks'
check "docs: who wins" workflow_says 'written project rule.*approved reference.*reviewer.*designer'

if [ -f "$DESIGNER" ]; then
  check "ui-designer: tools" eq "$(tools "$DESIGNER")" 'Bash Edit Glob Grep Read Skill Write mcp__chrome-devtools'
  check "ui-designer: description routes building work and names the reviewer" describes "$DESIGNER" '^Use to design, build or change a UI.*design-reviewer'
  check "designer: six shared design rules found" six_rules
  check "ui-designer: design rules are word for word the headless designer's" same_rules "$(cat "$DESIGNER")"
  check "ui-designer: an edited rule is caught" drifted "$(sed 's/one taste skill/main taste skill/' "$DESIGNER")"
  check "ui-designer: an edited verify rule is caught" drifted "$(sed 's/one confirm round/two confirm rounds/' "$DESIGNER")"
  check "ui-designer: no-ai-design-slop is a gate, not a second taste skill" says_re "$DESIGNER" 'no-ai-design-slop.*quality gate'
  check "ui-designer: opens one library skill, reads scripts before running them" says_re "$DESIGNER" 'one matching .SKILL\.md.*skill-library/mengto-skills/agent-skills/.*read a script before'
  check "ui-designer: repo design files and the card win over a skill" says_re "$DESIGNER" 'never overrides the repo.s design files or this card'
  check "ui-designer: 390px then desktop" says_re "$DESIGNER" '390px.*desktop'
  check "ui-designer: impeccable is the one taste skill" says_re "$DESIGNER" 'impeccable.*one taste skill'
  check "ui-designer: never turns the impeccable hooks on" says_re "$DESIGNER" 'never run .impeccable hooks on'
  check "ui-designer: ui-ux-pro-max is a checklist" says_re "$DESIGNER" 'ui-ux-pro-max.*checklist'
  check "ui-designer: names the size in the first line" says_re "$DESIGNER" 'first line names the size'
  check "ui-designer: three sizes" says_re "$DESIGNER" 'Tweak.*Feature.*Direction'
  check "ui-designer: a direction edits no product file" says_re "$DESIGNER" 'Direction.*Edit no product file'
  check "ui-designer: a new direction returns options" says_re "$DESIGNER" '2 or 3 options'
  check "ui-designer: options are standalone mockups in a new temp dir" says_re "$DESIGNER" 'standalone HTML mockups.*mktemp -d'
  check "ui-designer: options come as one image" says "$DESIGNER" 'options.png'
  check "ui-designer: the options image has both widths and labels" says_re "$DESIGNER" 'options\.png.*390px and 1440px.*A, B, C'
  check "ui-designer: a rejection is not answered with more options" says_re "$DESIGNER" 'rejects every option.*which is closest.*never answer a rejection with a longer list'
  check "ui-designer: a pick goes to design/refs and the log" says_re "$DESIGNER" 'picked option.*design/refs/.*each rejected option'
  check "ui-designer: a direction build waits for the owner's look" says "$DESIGNER" 'build-vs-ref.png'
  check "ui-designer: ends a direction build with the owner look" says "$DESIGNER" 'needs owner look'
  check "ui-designer: the owner look has both sizes and the merge waits" says_re "$DESIGNER" '390x844.*1440x900.*build-vs-ref\.png.*needs owner look.*holds the merge'
  check "ui-designer: features and tweaks do not wait for the owner" says_re "$DESIGNER" 'features and tweaks need no owner look'
  check "ui-designer: keeps a taste log" says_re "$DESIGNER" 'DESIGN\.md. section .## Decisions. holds one dated line per rule, newest first'
  check "ui-designer: a Decisions line outranks a skill and its own taste" says_re "$DESIGNER" 'line there outranks a skill and your own taste'
  check "ui-designer: writes only what the owner said or picked" says_re "$DESIGNER" 'never write a line the owner did not say or pick'
  check "ui-designer: a one-off nudge is not a rule" says_re "$DESIGNER" 'one-off nudge is not a rule'
  check "ui-designer: a tweak does not create DESIGN.md" says_re "$DESIGNER" 'a tweak does not create one'
  check "ui-designer: loads skills by size" says_re "$DESIGNER" 'Load by size.*Tweak: impeccable only.*no-ai-design-slop.*Motion skills only when the change adds or alters motion'
  check "ui-designer: the slop gates run for a feature or direction, never on a tweak" says_re "$DESIGNER" 'compact gates and removal test before the confirm round of a feature or direction'
  check "ui-designer: no slop gates on a small fix" not says_re "$DESIGNER" 'small fix'
  check "ui-designer: the owner's no at the look becomes a correction and a Decisions line" says_re "$DESIGNER" 'a no comes back as a correction plus a .## Decisions. line'
  check "ui-designer: that no always gets its line" says_re "$DESIGNER" "owner.s no at a direction look always gets its line"
  check "ui-designer: avoids impeccable animate, hooks, live and generate" says_re "$DESIGNER" 'Do not use impeccable.s animate, hooks, live or generate'
  check "ui-designer: compares the build with the approved reference" says_re "$DESIGNER" 'design/refs/. holds the approved reference.*screenshot it at the same two sizes'
  check "ui-designer: a missing reference behaviour is a defect" says_re "$DESIGNER" 'behaviour the reference has and the build lacks.*is a defect'
  check "ui-designer: names screenshots by view, state, width and theme" says "$DESIGNER" '<view>-<state>-<width>-<theme>.png'
  check "ui-designer: looks at its own screenshots" says_re "$DESIGNER" 'open every after screenshot'
  check "ui-designer: says so when the UI was not verified" says_re "$DESIGNER" 'not verified'
  check "ui-designer: asks for the reviewer after a feature or direction" says "$DESIGNER" 'needs design-reviewer'
  check "ui-designer: answers reviewer findings by ID" says_re "$DESIGNER" 'answer each by its ID: fixed, or disputed'
  check "ui-designer: an options round ends with its question, not a review request" says_re "$DESIGNER" 'feature or a direction build end with .needs design-reviewer.*options round ends with its question for the owner'
  check "ui-designer: a skill that cannot run is said and skipped, nothing downloaded" says_re "$DESIGNER" 'not installed or cannot run.*say so in the report and go on without it\. Download nothing'
  check "ui-designer: marks cross-project taste" says_re "$DESIGNER" 'Taste recorded.*cross-project'
  check "ui-designer: never merges or labels" says_re "$DESIGNER" 'never merge or label'
fi

if [ -f "$REVIEWER" ]; then
  check "design-reviewer: tools hold no Edit or Write" eq "$(tools "$REVIEWER")" 'Bash Glob Grep Read Skill mcp__chrome-devtools'
  check "design-reviewer: description routes running pages, not code or documents" describes "$REVIEWER" '^Use to review a running page.*not for code or design documents'
  check "design-reviewer: says the no-edit rule is an instruction" says_re "$REVIEWER" 'instruction, not an enforced limit'
  check "design-reviewer: the docs say it too" doc_says design-reviewer 'instruction, not an enforced limit'
  check "design-reviewer: reads Decisions first and scopes to what changed" says_re "$REVIEWER" 'Read .## Decisions. in DESIGN\.md first.*size, the views that changed.*approved reference.*not the whole site'
  check "design-reviewer: skills by size" says_re "$REVIEWER" 'Feature: audit-ai-design-slop only\. Direction: also impeccable.s read-only critique'
  check "design-reviewer: review-animations only when motion changed" says_re "$REVIEWER" 'Motion changed: review-animations'
  check "design-reviewer: ui-ux-pro-max only looks up a number" says_re "$REVIEWER" 'ui-ux-pro-max only to look up a number'
  check "design-reviewer: never turns the impeccable hooks on" says_re "$REVIEWER" 'never impeccable hooks'
  check "design-reviewer: impeccable saves nothing" says_re "$REVIEWER" 'read-only critique.*no snapshot'
  check "design-reviewer: opens the reference beside the build" says_re "$REVIEWER" 'approved reference, open it at the same sizes beside the build'
  check "design-reviewer: a missing reference behaviour is a medium defect" says_re "$REVIEWER" 'the reference has and the build lacks, which no Decisions line explains, is a medium defect'
  check "design-reviewer: plays and interrupts changed motion" says_re "$REVIEWER" 'play each transition and interrupt it half way'
  check "design-reviewer: a motion the fixture cannot trigger is not checked" says_re "$REVIEWER" 'fixture cannot trigger one, list it under Not checked'
  check "design-reviewer: a reference gap is judged against the design files" says_re "$REVIEWER" 'no variant at a size or theme, judge that one against the design files and say so'
  check "design-reviewer: samples a large walk and says what it skipped" says_re "$REVIEWER" 'too many combinations.*sample.*list the rest under Not checked'
  check "design-reviewer: a refused skill is said and skipped" says_re "$REVIEWER" 'not installed or the Skill tool refuses it, say so in one line and go on'
  check "design-reviewer: gives each defect an ID" says_re "$REVIEWER" 'each with an ID.*D1.*D2'
  check "design-reviewer: a broken written rule is a medium defect" says_re "$REVIEWER" 'medium also covers a broken line in .## Decisions. or another written rule.*cite the line.*drift from the approved reference'
  check "design-reviewer: an unwritten preference is taste" says_re "$REVIEWER" 'preference no project file states is taste'
  check "design-reviewer: has a re-review section" says "$REVIEWER" '## Re-review'
  check "design-reviewer: re-review covers only the listed findings" says_re "$REVIEWER" 'Re-review.*check only those and what the fix touched'
  check "design-reviewer: re-review adds a finding only if high" says_re "$REVIEWER" 'Raise a new finding only if it is high'
  check "design-reviewer: the file wins a dispute" says_re "$REVIEWER" 'the file wins and you withdraw it'
  check "design-reviewer: a dispute with no file withdraws nothing" says_re "$REVIEWER" 'dispute that cites no file withdraws nothing'
  check "design-reviewer: owner decision means only a Decisions line settles it" says_re "$REVIEWER" 'owner decision. when only a new or changed Decisions line can settle it'
  check "design-reviewer: a re-review gives one status line per earlier ID" says_re "$REVIEWER" 'one status line per earlier ID \(closed, withdrawn or still open\)'
  check "design-reviewer: remaining findings are defect or owner decision, no third round" says_re "$REVIEWER" 'mark each remaining finding .defect. or .owner decision. and stop: there is no third round'
  check "design-reviewer: audit-ai-design-slop is a removal checklist and this format wins" says_re "$REVIEWER" 'audit-ai-design-slop.*removal test.*format below wins'
  check "design-reviewer: changes no real data" says_re "$REVIEWER" 'never submit, send, pay for or delete'
  check "design-reviewer: walks the three questions" says_re "$REVIEWER" 'what is this.*what needs me.*what next'
  check "design-reviewer: every state" says_re "$REVIEWER" 'empty, busy, error and stale'
  check "design-reviewer: themes and keyboard" says_re "$REVIEWER" 'each theme.*keyboard|keyboard.*each theme'
  check "design-reviewer: measures contrast and target size, never estimates" says_re "$REVIEWER" 'measure, never estimate.*contrast.*target size'
  check "design-reviewer: a fix must fit the repo's design rules" says_re "$REVIEWER" 'check each fix against the repo.s design rules'
  check "design-reviewer: tries every control" says_re "$REVIEWER" 'every control'
  check "design-reviewer: a finding has its four parts" says_re "$REVIEWER" 'where.*goes wrong for the person.*evidence.*smallest fix'
  check "design-reviewer: taste is apart from defects" says_re "$REVIEWER" 'taste never blocks'
  check "design-reviewer: refines an approved direction" says_re "$REVIEWER" 'refine.*never redesign'
  check "design-reviewer: never asks for a reduced-motion opt-out" says_re "$REVIEWER" 'never ask for a .prefers-reduced-motion. opt-out'
  check "design-reviewer: lists what it could not check" says_re "$REVIEWER" 'not checked'
  check "design-reviewer: ends with a verdict" says_re "$REVIEWER" 'VERDICT: PASS.*VERDICT: BLOCK'
  check "design-reviewer: an unopened page is not a pass" says_re "$REVIEWER" 'not reviewed.*BLOCK'
fi

for text in 'https://github.com/MengTo/Skills' MIT e822e1e038c94172ed35ecf986c81249795bb7a8 no-ai-design-slop audit-ai-design-slop; do
  check "designer host setup names $text" grep -qF -- "$text" "$TEAM_DOC"
done

check "cards pass public-safety-check" bash -c 'cd "$1" && ./scripts/public-safety-check.sh claude/agents/ui-designer.md claude/agents/design-reviewer.md tests/design_agents_test.sh >/dev/null' _ "$REPO"

exit $fail
