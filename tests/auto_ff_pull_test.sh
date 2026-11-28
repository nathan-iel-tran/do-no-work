#!/bin/bash
# Runs auto-ff-pull against temp clones of a temp bare origin.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/auto-ff-pull.sh"
fail=0
tmp="$(mktemp -d)"
export HOME="$tmp/home"
mkdir -p "$HOME"
G=(git -c user.name=t -c user.email=t@t)

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
has() { case "$2" in *$3*) pass "$1" ;; *) bad "$1: got '$2'" ;; esac; }

run() {
  jq -n --arg d "$1" '{cwd:$d}' | bash "$HOOK" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext // empty'
}

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/seed" 2>/dev/null
"${G[@]}" -C "$tmp/seed" checkout -q -b main
echo 1 > "$tmp/seed/f"; git -C "$tmp/seed" add f; "${G[@]}" -C "$tmp/seed" commit -q -m one
git -C "$tmp/seed" push -q origin main
advance() { echo "$1" > "$tmp/seed/f"; "${G[@]}" -C "$tmp/seed" commit -q -am "$1"; git -C "$tmp/seed" push -q origin main; }
clone() { git clone -q "$tmp/origin.git" "$1" 2>/dev/null; }

clone "$tmp/up"
[ -z "$(run "$tmp/up")" ] && pass "up to date: silent" || bad "up to date spoke"

advance two
out="$(run "$tmp/up")"
has "clean and behind: fast-forwards" "$out" 'fast-forwarded 1 commit'
[ "$(cat "$tmp/up/f")" = two ] && pass "working tree updated" || bad "tree not updated"

clone "$tmp/dirty"
advance three
echo local > "$tmp/dirty/g"; git -C "$tmp/dirty" add g
out="$(run "$tmp/dirty")"
has "dirty and behind: left alone" "$out" 'uncommitted changes'
[ "$(cat "$tmp/dirty/f")" = two ] && pass "dirty tree not pulled" || bad "dirty tree changed"

clone "$tmp/div"
advance four
echo mine > "$tmp/div/h"; git -C "$tmp/div" add h; "${G[@]}" -C "$tmp/div" commit -q -m mine
out="$(run "$tmp/div")"
has "diverged: left alone" "$out" 'diverged'

git init -q "$tmp/noup"
[ -z "$(run "$tmp/noup")" ] && pass "no upstream: silent" || bad "no upstream spoke"
mkdir "$tmp/plain"
[ -z "$(run "$tmp/plain")" ] && pass "not a repo: silent" || bad "non-repo spoke"

clone "$tmp/gone"
git -C "$tmp/gone" remote set-url origin "$tmp/missing.git"
out="$(run "$tmp/gone")"
has "fetch failure reported" "$out" 'fetch failed'
exit $fail
