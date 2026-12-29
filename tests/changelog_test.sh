#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CL="$REPO/scripts/changelog.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
export TRASH_DIR="$TMP/trash"
W="$TMP/w"
mkdir "$W" && cd "$W"
git init -q . && git config user.email t@example.invalid && git config user.name t
mkdir changelog.d
echo readme > changelog.d/README.md
printf '# Changelog\n\n## Unreleased\n- feat-2: old two\n- fix-7: old fix\n' > CHANGELOG.md
git add -A && git commit -qm init

echo "-- next"
echo "frag" > changelog.d/feat-5.md
echo "frag" > changelog.d/docs-1.md
check "next feat skips changelog and fragments" '[ "$("$CL" next feat)" = feat-6 ]'
check "next fix skips changelog" '[ "$("$CL" next fix)" = fix-8 ]'
check "next docs skips fragment" '[ "$("$CL" next docs)" = docs-2 ]'
check "next chore starts at 1" '[ "$("$CL" next chore)" = chore-1 ]'
check "next rejects bad type" '! "$CL" next bogus 2>/dev/null'

echo "-- check"
check "check passes on good fragments" '"$CL" check >/dev/null'
echo "x" > changelog.d/oops.md
check "check flags bad name" '! out=$("$CL" check 2>&1) && echo "$out" | grep -q oops.md'
rm_frag() { mv "$1" "$TMP/"; }
rm_frag changelog.d/oops.md
printf 'one\ntwo\n' > changelog.d/fix-9.md
check "check flags two-line fragment" '! out=$("$CL" check 2>&1) && echo "$out" | grep -q fix-9.md'
: > changelog.d/fix-9.md
check "check flags empty fragment" '! "$CL" check >/dev/null 2>&1'
echo "dup" > changelog.d/fix-9.md
echo "dup" > changelog.d/feat-2.md
check "check flags ID already in CHANGELOG" '! out=$("$CL" check 2>&1) && echo "$out" | grep -q feat-2'
rm_frag changelog.d/feat-2.md

echo "-- check problem lines"
P="$TMP/pin"
mkdir -p "$P/changelog.d"
printf '# Changelog\n\n## Unreleased\n- docs-5: released\n- fix-4: released\n' > "$P/CHANGELOG.md"
echo readme > "$P/changelog.d/README.md"
echo x > "$P/changelog.d/oops.md"
: > "$P/changelog.d/feat-1.md"
printf 'one\ntwo\n' > "$P/changelog.d/fix-2.md"
printf 'one' > "$P/changelog.d/fix-3.md"
printf 'one\n\n' > "$P/changelog.d/fix-4.md"
printf 'one\ntwo\n' > "$P/changelog.d/docs-5.md"
echo ok > "$P/changelog.d/docs-6.md"
pin_expected="changelog.d/docs-5.md: must be exactly one non-empty line
changelog.d/docs-5.md: docs-5 already in CHANGELOG.md
changelog.d/feat-1.md: must be exactly one non-empty line
changelog.d/fix-2.md: must be exactly one non-empty line
changelog.d/fix-4.md: must be exactly one non-empty line
changelog.d/fix-4.md: fix-4 already in CHANGELOG.md
changelog.d/oops.md: bad filename"
export pin_expected
pin_out="$(cd "$P" && "$CL" check 2>&1 >/dev/null || true)"
export pin_out
check "check lists every problem in order" '[ "$pin_out" = "$pin_expected" ]'
check "check with problems exits 1 and prints nothing on stdout" '! (cd "$P" && "$CL" check >"$TMP/pin.out" 2>/dev/null) && [ ! -s "$TMP/pin.out" ]'
check "unterminated single line is accepted" '! echo "$pin_out" | grep -q fix-3'
check "check ignores README.md" '! echo "$pin_out" | grep -q README'

echo "-- compile text extraction"
C="$TMP/pc"
mkdir -p "$C/changelog.d"
printf '# Changelog\n\n## Unreleased\n' > "$C/CHANGELOG.md"
printf 'nine' > "$C/changelog.d/fix-9.md"
printf '\nthree' > "$C/changelog.d/feat-3.md"
(cd "$C" && "$CL" compile >/dev/null)
pc_body="$(sed -n '4,$p' "$C/CHANGELOG.md")"
export pc_body
check "compile keeps text of unterminated and leading-blank fragments" '[ "$pc_body" = "- feat-3: three
- fix-9: nine" ]'

echo "-- compile"
echo "nine" > changelog.d/fix-9.md
echo "ten" > changelog.d/feat-10.md
echo "chore one" > changelog.d/chore-1.md
git add -A
"$CL" compile >/dev/null
check "fragments removed" '[ "$(ls changelog.d)" = README.md ]'
body="$(sed -n '/## Unreleased/,$p' CHANGELOG.md | head -8 | tail -7)"
expected="- feat-5: frag
- feat-10: ten
- fix-9: nine
- docs-1: frag
- chore-1: chore one
- feat-2: old two
- fix-7: old fix"
export body expected
check "sorted under Unreleased" '[ "$body" = "$expected" ]'
before="$(cat CHANGELOG.md)"
out="$("$CL" compile)"
export before out
check "second compile no-op" '[ "$(cat CHANGELOG.md)" = "$before" ] && echo "$out" | grep -qi "no fragments"'

echo "-- compile --version"
echo "new thing" > changelog.d/feat-20.md
"$CL" compile --version v1.2.3 >/dev/null
check "dated heading created" 'grep -qE "^## v1\.2\.3 - [0-9]{1,2} [A-Z][a-z]{2} [0-9]{4}$" CHANGELOG.md'
check "fragment under version heading" '[ "$(grep -A1 "^## v1.2.3" CHANGELOG.md | tail -1)" = "- feat-20: new thing" ]'
check "Unreleased kept above" '[ "$(grep -n "^## Unreleased" CHANGELOG.md | cut -d: -f1)" -lt "$(grep -n "^## v1.2.3" CHANGELOG.md | cut -d: -f1)" ]'

echo "-- next across worktrees and branches"
mkrepo() {
  mkdir -p "$1" && git -C "$1" init -q . && git -C "$1" config user.email t@example.invalid && git -C "$1" config user.name t
  mkdir -p "$1/changelog.d" && echo readme > "$1/changelog.d/README.md"
  git -C "$1" add -A && git -C "$1" commit -qm init
}
nx() { (cd "$1" && "$CL" next "$2"); }

R="$TMP/r1"
mkrepo "$R"
git -C "$R" worktree add -q -b side-a "$TMP/r1-a"
git -C "$R" worktree add -q -b side-b "$TMP/r1-b"
check "no fragments or ID branches: fix-1" '[ "$(nx "$R" fix)" = fix-1 ]'
echo "x" > "$TMP/r1-a/changelog.d/fix-5.md"
check "uncommitted sibling fragment counts" '[ "$(nx "$TMP/r1-b" fix)" = fix-6 ]'
check "main worktree sees sibling fragment" '[ "$(nx "$R" fix)" = fix-6 ]'
git -C "$TMP/r1-a" add -A && git -C "$TMP/r1-a" commit -qm frag
git -C "$TMP/r1-a" mv changelog.d/fix-5.md changelog.d/fix-7.md
git -C "$TMP/r1-a" commit -qm bump
check "committed sibling fragment counts" '[ "$(nx "$TMP/r1-b" fix)" = fix-8 ]'
check "sibling fragment does not leak into other types" '[ "$(nx "$TMP/r1-b" feat)" = feat-1 ]'

R="$TMP/r2"
mkrepo "$R"
git -C "$R" branch fix-9-something
check "local branch reserves ID" '[ "$(nx "$R" fix)" = fix-10 ]'
git -C "$R" update-ref refs/remotes/origin/chore-12-x HEAD
check "remote-tracking branch reserves ID" '[ "$(nx "$R" chore)" = chore-13 ]'
git -C "$R" branch feat-40-x
check "other type branch does not move fix" '[ "$(nx "$R" fix)" = fix-10 ]'
check "branch reserves its own type" '[ "$(nx "$R" feat)" = feat-41 ]'
git -C "$R" branch fix-30
check "branch that is only the ID reserves it" '[ "$(nx "$R" fix)" = fix-31 ]'
git -C "$R" update-ref refs/remotes/other/docs-50-x HEAD
check "non-origin remote reserves nothing" '[ "$(nx "$R" docs)" = docs-1 ]'

R="$TMP/r3"
mkrepo "$R"
git -C "$R" branch fix-9x
git -C "$R" branch prefix-fix-9
git -C "$R" branch hotfix-9-a
git -C "$R" branch feature/fix-9
check "look-alike branch names reserve nothing" '[ "$(nx "$R" fix)" = fix-1 ]'

R="$TMP/r4"
mkrepo "$R"
git -C "$R" worktree add -q -b gone "$TMP/r4-gone"
echo x > "$TMP/r4-gone/changelog.d/fix-4.md"
mv "$TMP/r4-gone" "$TMP/r4-moved"
check "deleted worktree directory is skipped" '[ "$(nx "$R" fix)" = fix-1 ]'

R="$TMP/r5"
mkrepo "$R"
mkdir "$TMP/fakebin"
printf '[ "$1" = worktree ] && exit 1\nexec %s "$@"\n' "$(command -v git)" | stub_install "$TMP/fakebin" git
check "failing git worktree list fails next with no ID" '! out=$(cd "$R" && PATH="$TMP/fakebin:$PATH" "$CL" next fix 2>/dev/null) && [ -z "$out" ]'
printf '[ "$1" = for-each-ref ] && exit 1\nexec %s "$@"\n' "$(command -v git)" | stub_install "$TMP/fakebin" git
check "failing git for-each-ref fails next with no ID" '! out=$(cd "$R" && PATH="$TMP/fakebin:$PATH" "$CL" next fix 2>/dev/null) && [ -z "$out" ]'

R="$TMP/r6 with space"
mkrepo "$R"
git -C "$R" worktree add -q -b spaced "$TMP/r6 sibling"
echo x > "$TMP/r6 sibling/changelog.d/fix-3.md"
check "worktree path with a space counts" '[ "$(nx "$R" fix)" = fix-4 ]'
git -C "$R" tag fix-20-t
git -C "$R" branch fix-20-t
check "branch sharing a tag name still reserves" '[ "$(nx "$R" fix)" = fix-21 ]'

N="$TMP/plain"
mkdir -p "$N/changelog.d"
echo x > "$N/changelog.d/fix-3.md"
check "outside a git repo uses local files" '[ "$(nx "$N" fix)" = fix-4 ]'

E="$TMP/empty"
mkdir -p "$E"
check "outside a repo with no changelog fails with no ID" '! out=$(cd "$E" && "$CL" next fix 2>/dev/null) && [ -z "$out" ]'
check "outside a repo with no changelog says why" 'err=$(cd "$E" && "$CL" next fix 2>&1 >/dev/null || true); echo "$err" | grep -q "no changelog"'
check "check outside a repo with no changelog fails" '! (cd "$E" && "$CL" check >/dev/null 2>&1)'
check "compile outside a repo with no changelog fails and creates nothing" '! (cd "$E" && "$CL" compile >/dev/null 2>&1) && [ ! -e "$E/CHANGELOG.md" ]'
check "absolute path from a checkout subdirectory still resolves the repo" '[ "$(cd "$R" && mkdir -p sub && cd sub && "$CL" next fix)" = fix-21 ]'

exit "$fail"
