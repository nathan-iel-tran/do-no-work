#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILL="$REPO/claude/skills/floor/SKILL.md"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

front="$(awk 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} NR>1{print}' "$SKILL")"

check "frontmatter name is floor" "grep -qx 'name: floor' <<<\"\$front\""
check "frontmatter has argument-hint" "grep -q '^argument-hint:' <<<\"\$front\""
check "frontmatter has allowed-tools" "grep -q '^allowed-tools:' <<<\"\$front\""
for phrase in "why is this slow" "floor ledger" "cut CI time" "resource use" "complexity of" "/floor"; do
  check "description triggers on: $phrase" "tr '\n' ' ' <<<\"\$front\" | tr -s ' ' | grep -qF -- '$phrase'"
done
check "allowed-tools grants no Edit" "! grep '^allowed-tools:' <<<\"\$front\" | grep -qw Edit"
check "ledger header present" "grep -qF '| Cost | Now | Floor | Floor reason | Gap |' '$SKILL'"
check "report header present" "grep -qF '| What | Before | After | Change | Runs |' '$SKILL'"
check "builders are sonnet implementers" "grep -q 'subagent_type: implementer' '$SKILL' && grep -q 'model: sonnet' '$SKILL'"
check "fix cap of 5" "grep -q 'at most 5 fixes' '$SKILL'"
check "investigator spawn spelled out" "grep -q 'subagent_type: investigator' '$SKILL'"
check "needs-review procedure inline" "grep -q 'needs review' '$SKILL' && grep -q 'Cap 3 review rounds' '$SKILL'"
check "PASS at the review cap still pushes" "grep -q 'a PASS still goes to a fresh builder to push' '$SKILL'"
check "measure-only flag documented" "grep -q -- '--measure-only' '$SKILL'"
check "noise gate present" "grep -q 'Noise gate' '$SKILL'"
check "never section present" "grep -q '^## Never' '$SKILL'"
check "under 150 lines" "[ \"\$(wc -l <'$SKILL')\" -le 150 ]"
check "documented in skills.md" "grep -q '^### \`floor\`' '$REPO/docs/skills.md'"
check "listed in REFERENCE.md" "grep -q 'skills.md#floor' '$REPO/docs/REFERENCE.md'"

exit "$fail"
