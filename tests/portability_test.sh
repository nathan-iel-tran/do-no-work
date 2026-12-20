#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
fail=0

scan() {
  local name="$1" pattern="$2" hits
  hits=$(git ls-files bin scripts tests install.sh claude/hooks claude/settings.example.json |
    grep -v '^tests/portability_test.sh$' |
    xargs grep -nE -- "$pattern" 2>/dev/null || true)
  if [ -n "$hits" ]; then
    echo "FAIL $name"
    printf '%s\n' "$hits" | sed 's/^/     /'
    fail=1
  else
    echo "ok   $name"
  fi
}

guard_hits=$(cd claude/hooks && grep -n '<<<' autonomy-gate.sh openspec-autonomy.sh team-chief-write-guard.sh worktree-guard.sh protect-lint-config.sh block-secrets.sh gate-self-merge.sh post-pr-create.sh || true)
if [ -n "$guard_hits" ]; then
  echo "FAIL no here-string in a guard hook (it needs a temp file and fails open without one)"
  printf '%s\n' "$guard_hits" | sed 's/^/     /'
  fail=1
else
  echo "ok   no here-string in a guard hook (it needs a temp file and fails open without one)"
fi
scan "no grep -P in scripts, hooks or the settings example (BSD grep lacks it)" 'grep +-[a-zA-Z]*P'
scan "no string compare on wc -l (BSD wc pads)" '"\$\(wc -l[^)]*\)" *!?= '
scan "no escaped quotes inside \${var:-default} (bash 3.2 keeps the backslashes)" '\$\{[A-Za-z_]+:-[^}]*\\"'
scan "no case statement inside \$( ) (bash 3.2 reads the pattern's ) as the end of the substitution)" '\$\( *case '

bre_hits=""
for f in $(git ls-files 'claude/hooks/*.sh' 'bin/*' install.sh); do
  head -1 "$f" | grep -q bash || continue
  vars=$(grep -oE '=~ +"?\$\{?[A-Za-z_][A-Za-z_0-9]*' "$f" | grep -oE '[A-Za-z_][A-Za-z_0-9]*$' | sort -u | paste -sd'|' - || true)
  hits=$(grep -nE -- "=~.*\\\\b${vars:+|^[[:space:]]*($vars)[+]?=.*\\\\b}" "$f" || true)
  [ -n "$hits" ] && bre_hits+=$(printf '%s\n' "$hits" | sed "s#^#$f:#")$'\n'
done
if [ -n "$bre_hits" ]; then
  echo "FAIL no \\b in a bash [[ =~ ]] pattern (bash 3.2 on macOS has no word boundary; use (^|[^[:alnum:]_]))"
  printf '%s' "$bre_hits" | sed 's/^/     /'
  fail=1
else
  echo "ok   no \\b in a bash [[ =~ ]] pattern (bash 3.2 on macOS has no word boundary)"
fi
dup_hits=""
for f in $(git ls-files 'claude/hooks/*.sh' 'bin/*' install.sh 'scripts/*.sh'); do
  d=$(grep -oE '^[A-Za-z_][A-Za-z_0-9]*\(\) *\{' "$f" | sed 's/(.*//' | sort | uniq -d || true)
  [ -n "$d" ] && dup_hits+=$(printf '%s\n' "$d" | sed "s#^#$f: #")$'\n'
done
if [ -n "$dup_hits" ]; then
  echo "FAIL no function defined twice in one file (the later copy silently wins)"
  printf '%s' "$dup_hits" | sed 's/^/     /'
  fail=1
else
  echo "ok   no function defined twice in one file"
fi
exit $fail
