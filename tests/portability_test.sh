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
scan "no escaped quotes inside \${var:-default} (bash 3.2 keeps the backslashes)" '\$\{[A-Za-z_0-9]+:-[^}]*\\"'
scan "no literal brace as a \${var:-default} (bash 3.2 mis-parses it; set the default on its own line)" '\$\{[A-Za-z_0-9]+:-\\?\{'
scan "no case statement inside \$( ) (bash 3.2 reads the pattern's ) as the end of the substitution)" '\$\( *case '
TAR_PIPE='(^|[^|])\|[^|]*(^|[[:space:](])tar +(([^|]* )?-[a-zA-Z]*x[a-zA-Z]*|[a-zA-Z]*x[a-zA-Z]*)( |$|\))'
tar_pipe_fixture() {
  local line="$1" want="$2" got=no
  printf '%s\n' "$line" | grep -Eq -- "$TAR_PIPE" && got=yes
  if [ "$got" = "$want" ]; then
    echo "ok   tar pipe scan: $want for: $line"
  else
    echo "FAIL tar pipe scan: wanted $want, got $got for: $line"
    fail=1
  fi
}
tar_pipe_fixture '(cd "$s" && tar -cf - .) | (cd "$d" && tar -xf -)' yes
tar_pipe_fixture 'tar -cf - . | (cd "$d" && tar xf -)' yes
tar_pipe_fixture 'git archive HEAD | tar -x -C "$d"' yes
tar_pipe_fixture 'git archive HEAD | tar -C "$d" -xf -' yes
tar_pipe_fixture 'cat a.tar | tar xzf -' yes
tar_pipe_fixture 'tar --exclude=.git -cf "$d/a.tar" .' no
tar_pipe_fixture 'tar --exclude .git --exclude node_modules -cf "$d/a.tar" .' no
tar_pipe_fixture 'build || tar -xf "$d/a.tar"' no
tar_pipe_fixture 'tar -cf "$d/a.tar" -T - && tar -xf "$d/a.tar" -C "$o"' no
tar_pipe_fixture 'git ls-files | tar -cf "$d/a.tar" -T -' no

tar_hits=$(git ls-files bin scripts tests install.sh claude/hooks | grep -v '^tests/portability_test.sh$' |
  xargs grep -nE -- "$TAR_PIPE" 2>/dev/null || true)
if [ -n "$tar_hits" ]; then
  echo "FAIL no tar | tar copy (the extractor stops at the end marker and the creator dies of a broken pipe; archive to a file)"
  printf '%s\n' "$tar_hits" | sed 's/^/     /'
  fail=1
else
  echo "ok   no tar | tar copy in bin, scripts, tests, install.sh or hooks"
fi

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
