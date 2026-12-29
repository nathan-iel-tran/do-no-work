#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

line_with() { grep -F -- "$2" "$1" | head -1; }
names() { local line="$1" f="$2"; case "$line" in *"$f"*) return 0 ;; esac; return 1; }

guard_files() {
  awk '/^GUARD_FILES="/ { sub(/^GUARD_FILES="/, ""); f = 1 } f { line = $0; sub(/"$/, "", line); print line } /"$/ { f = 0 }' "$REPO/bin/dnw-apply"
}
protected_files() { sed -n 's/^_TEAM_MECHANIC_PROTECTED_FILES="\(.*\)"$/\1/p' "$REPO/bin/team-lib.sh" | tr ' ' '\n'; }
land_guard_bins() {
  awk '/^GUARD=\$\(words/ { f = 1 } /^GUARD_DIRS=/ { f = 0 } f' "$REPO/claude/skills/land/land.sh" | grep -o 'bin/[A-Za-z0-9_.*-]*' | sort -u
}
lib_guards() { guard_files | grep -E '^bin/team-.*\.sh$'; }
doc_guards() { guard_files | grep -E '^(bin/|claude/agents/)'; }

GUARD_RE="$(sed -n "s/^GUARD_RE='\(.*\)'$/\1/p" "$REPO/bin/team-mechanic")"
TEAM_DOC="$REPO/docs/team.md"
SKILLS_DOC="$REPO/docs/skills.md"
MECH_CARD="$REPO/claude/agents/mechanic.md"

check "the guard-file set is read from dnw-apply" test "$(guard_files | wc -l)" -ge 15
check "the protected set is read from team-lib.sh" test "$(protected_files | wc -l)" -ge 4

while IFS= read -r f; do
  check "GUARD_RE in team-mechanic matches $f" bash -c 'printf "%s\n" "$1" | grep -qE "$2"' _ "$f" "$GUARD_RE"
done <<<"$(guard_files)"

while IFS= read -r f; do
  check "_TEAM_MECHANIC_PROTECTED_FILES holds the guard library $f" bash -c 'protected="$(sed -n "s/^_TEAM_MECHANIC_PROTECTED_FILES=\"\(.*\)\"\$/\1/p" "$1")"; case " $protected " in *" $2 "*) exit 0 ;; esac; exit 1' _ "$REPO/bin/team-lib.sh" "$f"
done <<<"$(lib_guards)"

GUARD_BULLET="$(line_with "$TEAM_DOC" '**Guard files.**')"
while IFS= read -r f; do
  check "docs/team.md guard-files bullet names $f" names "$GUARD_BULLET" "\`$f\`"
done <<<"$(doc_guards)"

while IFS= read -r f; do
  check "docs/team.md Files table has a row for $f" grep -qF "| [\`$f\`](../$f)" "$TEAM_DOC"
done <<<"$(lib_guards)"

DENY_FILE="$(grep -l '^DENY_RULES=' "$REPO"/bin/* | head -1)"
DENY_LINE="$(line_with "$TEAM_DOC" 'one list, `DENY_RULES` in')"
check "docs/team.md names the file that defines DENY_RULES" names "$DENY_LINE" "\`bin/${DENY_FILE##*/}\`"

MECH_PARA="$(line_with "$TEAM_DOC" 'reported as an outside cause')"
while IFS= read -r f; do
  check "docs/team.md mechanic paragraph names the protected file $f" names "$MECH_PARA" "\`$f\`"
done <<<"$(protected_files)"

LAND_LINE="$(line_with "$SKILLS_DOC" '`land.sh check <owner/repo>')"
while IFS= read -r f; do
  check "docs/skills.md land.sh check card names the guard path $f" names "$LAND_LINE" "\`$f\`"
done <<<"$(land_guard_bins)"

MECH_REPAIR="$(line_with "$MECH_CARD" 'a cause there is `outside`')"
while IFS= read -r f; do
  check "mechanic.md repair-mode guard list names $f" names "$MECH_REPAIR" "\`$f\`"
done <<<"$(protected_files)"

MECH_BUILD="$(line_with "$MECH_CARD" 'In build mode never edit')"
while IFS= read -r f; do
  check "mechanic.md build-mode list names $f" names "$MECH_BUILD" "\`$f\`"
done <<<"$(protected_files | grep -E '^bin/team-.*\.sh$')"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
