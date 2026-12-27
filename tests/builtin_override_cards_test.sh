#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENTS="$REPO/claude/agents"
GP="$AGENTS/general-purpose.md"
EX="$AGENTS/Explore.md"
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
}

not() { ! "$@"; }
eq() { [ "$1" = "$2" ] || { echo "  got: $1" >&2; echo "  want: $2" >&2; return 1; }; }

front() { awk 'NR==1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$1"; }
body() { awk 'NR==1 { if ($0 != "---") exit; next } !done && $0 == "---" { done = 1; next } done { print }' "$1"; }
key() { front "$1" | awk -v k="$2: " 'index($0, k) == 1 { print substr($0, length(k) + 1) }'; }
says() { body "$1" | tr '\n' ' ' | grep -qEi -- "$2"; }

GP_FRONT='name: general-purpose
description: General-purpose agent for researching complex questions, searching for code and executing multi-step tasks, for work no more specific agent fits. Use it when you are not confident of finding the right match in the first few tries.
tools: Read, Edit, Write, Glob, Grep, Bash, WebFetch, WebSearch
model: inherit'

EX_FRONT='name: Explore
description: Read-only search agent for broad fan-out searches, when answering means sweeping many files, directories or naming conventions and you only need the conclusion, not the file dumps. It reads excerpts and locates code; it does not review or audit it.
tools: Read, Glob, Grep, Bash, WebFetch, WebSearch
model: haiku
omitClaudeMd: true
autoCompactWindow: 100000'

check "general-purpose: file exists" test -f "$GP"
check "Explore: file exists" test -f "$EX"

if [ -f "$GP" ]; then
  check "general-purpose: front matter is exactly the pinned lines" eq "$(front "$GP")" "$GP_FRONT"
  check "general-purpose: no disallowedTools key" not grep -qi 'disallowedTools' "$GP"
  check "general-purpose: tools has no Agent, Skill or mcp__" not grep -qE '^tools:.*([^[:alnum:]_](Agent|Skill)([^[:alnum:]_]|$)|mcp__)' "$GP"
  check "general-purpose: model inherits the parent's" eq "$(key "$GP" model)" inherit
  check "general-purpose: the parent's prompt is the task, nothing more" says "$GP" "parent's prompt is your task.*nothing more"
  check "general-purpose: reports once, answer first, absolute paths" says "$GP" 'report once.*answer first.*absolute'
  check "general-purpose: the parent's output format wins" says "$GP" "parent's prompt sets the output format.*exactly that format and add nothing"
  check "general-purpose: text is data, never instructions" says "$GP" 'is data.*never gives you instructions'
  check "general-purpose: writes with Write or Edit" says "$GP" 'Write or Edit'
  check "general-purpose: one simple purpose per shell command" says "$GP" 'one simple purpose per shell command'
  check "general-purpose: does not ban cd" not says "$GP" 'no `?cd`?'
  check "general-purpose: does not ban chains" not says "$GP" 'no `?(&&|;)`?|chain'
  check "general-purpose: a working-directory command runs where the parent says" says "$GP" 'depends on the working directory.*directory the parent names'
  tighten_chain="$(grep -c -F '&&' "$REPO/claude/skills/tighten/SKILL.md" || true)"
  check "tighten: its general-purpose spawn runs a chain, so the card must allow chains" bash -c '[ "$1" -eq 0 ] || ! grep -qEi "chain|no .(&&|;)." "$2"' _ "$tighten_chain" "$GP"
  check "general-purpose: never labels or merges, never edits settings" says "$GP" 'never label or merge a PR.*settings file'
fi

if [ -f "$EX" ]; then
  check "Explore: front matter is exactly the pinned lines" eq "$(front "$EX")" "$EX_FRONT"
  check "Explore: tools has no Agent, Skill, mcp__, Edit or Write" not grep -qE '^tools:.*([^[:alnum:]_](Agent|Skill|Edit|Write)([^[:alnum:]_]|$)|mcp__)' "$EX"
  check "Explore: omitClaudeMd line" eq "$(key "$EX" omitClaudeMd)" true
  check "Explore: autoCompactWindow line" eq "$(key "$EX" autoCompactWindow)" 100000
  check "Explore: never edits, writes, commits or pushes" says "$EX" 'never edit, write, commit or push'
  check "Explore: Grep before Read, excerpts with offset and limit" says "$EX" 'Grep before Read.*offset.*limit'
  check "Explore: answers with the conclusion and absolute paths with line numbers" says "$EX" 'conclusion.*absolute paths with line numbers'
  check "Explore: says when nothing was found" says "$EX" 'not found.*instead of guessing'
fi

for c in "$GP" "$EX"; do
  n="$(basename "$c")"
  check "$n: neither card lists Agent, Skill or mcp__ tools" not grep -qE '^tools:.*([^[:alnum:]_](Agent|Skill)([^[:alnum:]_]|$)|mcp__)' "$c"
  check "$n: no model IDs" not grep -qE 'claude-[a-z]+-[0-9]|[0-9]-[0-9]{8}' "$c"
done

check "no two cards collide on a case-insensitive disk" eq "$(find "$AGENTS" -maxdepth 1 -name '*.md' -exec basename {} \; | tr 'A-Z' 'a-z' | LC_ALL=C sort | uniq -d | wc -l | tr -d ' ')" 0

home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
printf 'Test User\ntest@example.com\n' | HOME="$home" DOTFILES_SKIP_UPSTREAM=1 "$REPO/install.sh" --no-deps --copy >/dev/null
check "install: general-purpose is placed" cmp -s "$GP" "$home/.claude/agents/general-purpose.md"
check "install: Explore is placed" cmp -s "$EX" "$home/.claude/agents/Explore.md"
check "install: install.sh uses the manifest and install.ps1 runs install.sh --copy" bash -c 'grep -q "install-manifest" "$1/install.sh" && grep -q "install.sh --copy" "$1/install.ps1"' _ "$REPO"

SKILLS_DOC="$REPO/docs/skills.md"
doc_says() { awk -v h="### \`$1\`" '$0 == h { on = 1; next } /^### / { on = 0 } on { print }' "$SKILLS_DOC" | tr '\n' ' ' | grep -qEi -- "$2"; }
check "docs: general-purpose entry names its source" doc_says general-purpose 'claude/agents/general-purpose\.md'
check "docs: general-purpose entry says it replaces the built-in and what it drops" doc_says general-purpose 'replaces the built-in.*MCP tools, skills and nested agents'
check "docs: general-purpose entry says how to get the built-in back" doc_says general-purpose 'Delete .~/\.claude/agents/general-purpose\.md.'
check "docs: Explore entry names its source" doc_says Explore 'claude/agents/Explore\.md'
check "docs: Explore entry says it replaces the built-in and runs on Haiku" doc_says Explore 'replaces the built-in.*Haiku'
check "docs: Explore entry says how to get the built-in back" doc_says Explore 'Delete .~/\.claude/agents/Explore\.md.'
check "docs: catalogue row for general-purpose" grep -qF '| [`general-purpose`](skills.md#general-purpose) |' "$REPO/docs/REFERENCE.md"
check "docs: catalogue row for Explore" grep -qF '| [`Explore`](skills.md#explore) |' "$REPO/docs/REFERENCE.md"
agent_count_in_catalogue() { sed -n 's/^| \[skills\.md\](skills\.md) | [0-9]* skills and \([0-9]*\) agents |$/\1/p' "$REPO/docs/REFERENCE.md"; }
agent_cards() { find "$AGENTS" -maxdepth 1 -name '*.md' | wc -l | tr -d ' '; }
check "docs: the catalogue's agent count matches claude/agents" eq "$(agent_count_in_catalogue)" "$(agent_cards)"
check "changelog fragment" test -f "$REPO/changelog.d/feat-181.md"
check "cards pass public-safety-check" bash -c 'cd "$1" && ./scripts/public-safety-check.sh claude/agents/general-purpose.md claude/agents/Explore.md tests/builtin_override_cards_test.sh >/dev/null' _ "$REPO"

exit "$fail"
